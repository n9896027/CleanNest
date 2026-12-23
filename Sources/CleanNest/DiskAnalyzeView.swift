import AppKit
import SwiftUI
import CleanNestCore

struct DiskAnalyzeView: View {
    @EnvironmentObject private var store: AppStore
    @State private var ledgerPerspective: DiskLedgerPerspective
    @State private var taskSection: DiskTaskSection = .overview
    @State private var treemapExpanded = true
    @State private var treemapColorMode: TreemapColorMode = .category
    @State private var focusedPreviewEntry: DiskEntry?
    @State private var previewOwnerID = UUID()
    @State private var focusSearchRequestCount = 0

    private var parentFolderURL: URL? {
        let current = store.diskRoot.standardizedFileURL
        guard current.path != "/" else { return nil }
        let parent = current.deletingLastPathComponent().standardizedFileURL
        return parent.path == current.path ? nil : parent
    }

    private enum DiskTaskSection: String, CaseIterable, Identifiable {
        case overview = "先看空间"
        case decisions = "处理建议"
        case details = "核对详情"

        var id: String { rawValue }
    }

    init() {
        let requested = ProcessInfo.processInfo.environment["CLEANNEST_SNAPSHOT_DISK_PERSPECTIVE"]
        _ledgerPerspective = State(initialValue: DiskLedgerPerspective(rawValue: requested ?? "") ?? .directory)
    }

    var body: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                PageHeader(
                    title: "磁盘浏览",
                    subtitle: "从文件夹大小出发，找到空间真正去了哪里。"
                ) {
                    HStack(spacing: 8) {
                        Button {
                            chooseFolder()
                        } label: {
                            Label("选择文件夹", systemImage: "folder.badge.plus")
                        }
                        .cnGlassButton()
                        CNCeramicActionButton(
                            title: store.diskHasScanned ? "刷新变化" : "开始分析",
                            symbol: "arrow.clockwise",
                            disabled: store.isWorking
                        ) {
                            Task { await store.analyze() }
                        }
                        Menu {
                            Button {
                                Task { await store.analyze(deepRefresh: true) }
                            } label: {
                                Label("深度刷新（忽略缓存与条目上限）", systemImage: "arrow.triangle.2.circlepath")
                            }
                            .disabled(store.isWorking)
                            Button {
                                Task { await store.clearDiskScanCache() }
                            } label: {
                                Label("清除上次扫描缓存", systemImage: "trash")
                            }
                            .disabled(store.isWorking)
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .accessibilityLabel(CNL10n.string("磁盘扫描与缓存选项"))
                        .fixedSize()
                        if store.diskScanProgress != nil || store.diskEvidenceProgress != nil {
                            Button("取消", role: .cancel) {
                                store.cancelDiskAnalysis()
                            }
                        }
                    }
                }

                HStack(spacing: 12) {
                    CNSegmentedFilterBar(
                        items: [
                            CNSegmentedFilterItem(id: false, title: CNL10n.string("目录与空间归因")),
                            CNSegmentedFilterItem(id: true, title: CNL10n.string("系统数据"))
                        ],
                        selection: $store.diskShowsSystemData
                    )
                    Spacer(minLength: 8)
                    if store.diskShowsSystemData {
                        Text(CNL10n.string("并排查看 Docker、模型与系统缓存用途；切回保留原目录与色阶"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                if store.diskShowsSystemData {
                    SystemDataView(
                        state: store.systemDataState,
                        embeddedInDiskBrowser: true,
                        onAnalyzeDirectory: { url in
                            store.diskShowsSystemData = false
                            Task { await store.analyze(url) }
                        }
                    )
                } else {
                pathBar
                if let entries = store.diskReport?.entries, !entries.isEmpty {
                    DiskReliefView(entries: Array(entries.prefix(4)))
                }

                if store.diskScanProgress != nil || store.diskEvidenceProgress != nil {
                    diskProgressCard
                }

                if let detail = store.diskPrivacyNoticeDetail {
                    SurfaceCard(tint: store.diskPrivacyNoticeWasBlocked ? CNTheme.warning : CNTheme.cyan) {
                        HStack(alignment: .center, spacing: 12) {
                            Image(systemName: store.diskPrivacyNoticeWasBlocked ? "lock.shield" : "checkmark.shield")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(store.diskPrivacyNoticeWasBlocked ? CNTheme.warning : CNTheme.cyan)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(CNL10n.string(
                                    store.diskPrivacyNoticeWasBlocked
                                        ? "这个系统隐藏文件夹需要开启访问权限才能看"
                                        : (store.fullDiskAccessProbeIsRunning
                                            ? "正在检查隐藏文件夹权限"
                                            : "快速免打扰扫描（已自动绕开隐私弹窗目录）")
                                ))
                                .font(.subheadline.weight(.semibold))
                                Text(detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 8)
                            HStack(spacing: 8) {
                                Button("去系统设置开启") {
                                    store.openFullDiskAccessSettings()
                                }
                                .controlSize(.small)
                                .cnGlassButton()

                                Button("我开好了，重扫一遍") {
                                    Task {
                                        await store.refreshFullDiskAccessProbe()
                                        if !store.isWorking {
                                            await store.analyze(store.diskRoot, deepRefresh: true)
                                        }
                                    }
                                }
                                .controlSize(.small)
                                .cnGlassButton()
                                .disabled(store.isWorking || store.fullDiskAccessProbeIsRunning)
                            }
                        }
                    }
                }

                if !store.diskHasScanned && store.diskPartialReport == nil {
                    SurfaceCard(
                        title: "选择一个范围立即透视空间去向",
                        symbol: "chart.pie.fill",
                        prominence: .prominent,
                        tint: CNTheme.accent
                    ) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("无需预先开启完全磁盘访问即可直接扫描主目录或整块启动盘（隐私沙盒目录会自动跳过，零弹窗）。")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)

                            Text(emptyTargetDetail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)

                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 10) {
                                    CNCeramicActionButton(
                                        title: "分析个人主目录（最快）",
                                        symbol: "house",
                                        disabled: store.isWorking
                                    ) {
                                        Task { await store.analyze(FileManager.default.homeDirectoryForCurrentUser) }
                                    }
                                    Button {
                                        Task { await store.analyze(AppStore.startupDiskRoot) }
                                    } label: {
                                        Label(CNL10n.format("分析整块 %@", store.startupDiskDisplayName), systemImage: "internaldrive")
                                    }
                                    .cnGlassButton()
                                    .disabled(store.isWorking)

                                    Button {
                                        chooseFolder()
                                    } label: {
                                        Label("选择任意文件夹…", systemImage: "folder.badge.plus")
                                    }
                                    .cnGlassButton()
                                    .disabled(store.isWorking)
                                }
                                VStack(alignment: .leading, spacing: 8) {
                                    CNCeramicActionButton(
                                        title: "分析个人主目录（最快）",
                                        symbol: "house",
                                        disabled: store.isWorking
                                    ) {
                                        Task { await store.analyze(FileManager.default.homeDirectoryForCurrentUser) }
                                    }
                                    Button {
                                        Task { await store.analyze(AppStore.startupDiskRoot) }
                                    } label: {
                                        Label(CNL10n.format("分析整块 %@", store.startupDiskDisplayName), systemImage: "internaldrive")
                                    }
                                    .cnGlassButton()
                                    .disabled(store.isWorking)
                                }
                            }
                        }
                    }

                    SpaceSavingAdvisorCard()
                } else if let report = store.diskPartialReport ?? store.diskReport {
                    capacityMetricCards(report)

                    taskSwitcher

                    switch taskSection {
                    case .overview:
                        if !report.entries.isEmpty {
                            DiskTreemapView(
                                report: report,
                                isExpanded: $treemapExpanded,
                                colorMode: $treemapColorMode,
                                onFocusPreview: { focusedPreviewEntry = $0 },
                                onQuickLook: { entry in
                                    focusedPreviewEntry = entry
                                    let opened = QuickLookPreviewController.shared.togglePreview(
                                        url: entry.url,
                                        title: entry.name,
                                        ownerID: previewOwnerID
                                    )
                                    if !opened {
                                        store.revealInFinder(entry.url)
                                    }
                                }
                            )
                        }
                        DiskPerspectiveLedgerPanel(
                            report: report,
                            evidenceReport: store.diskEvidenceReport,
                            perspective: $ledgerPerspective,
                            focusSearchRequestCount: focusSearchRequestCount,
                            keyboardNavigationEnabled: !store.diskShowsSystemData && taskSection == .overview,
                            onScrollToRow: { rowScrollID in
                                staticUpdate {
                                    scrollProxy.scrollTo(rowScrollID, anchor: .center)
                                }
                            },
                            onFocusPreview: { focusedPreviewEntry = $0 },
                            onQuickLook: { entry in
                                focusedPreviewEntry = entry
                                QuickLookPreviewController.shared.togglePreview(
                                    url: entry.url,
                                    title: entry.name,
                                    ownerID: previewOwnerID
                                )
                            }
                        )
                    case .decisions:
                        if store.diskPartialReport == nil {
                            DiskDecisionCenter(
                                report: report,
                                onFocusPreview: { focusedPreviewEntry = $0 },
                                onQuickLook: { entry in
                                    focusedPreviewEntry = entry
                                    QuickLookPreviewController.shared.togglePreview(
                                        url: entry.url,
                                        title: entry.name,
                                        ownerID: previewOwnerID
                                    )
                                }
                            )
                        } else {
                            InlineBanner(
                                title: "分析完成后才能给出处理建议",
                                detail: "当前仍在汇总文件用途与安全边界。你可以先在“先看空间”查看已出现的目录；不会根据部分结果推荐处理。",
                                kind: .info
                            )
                        }
                    case .details:
                        DiskDetailsWorkspace(report: report)
                    }

                    if store.diskPartialReport == nil {
                        InlineBanner(
                            title: "浏览页保持只读",
                            detail: "这里负责解释和决策，不会从任意文件夹直接删除内容。请先在 Finder 中确认，或使用“清理空间”里的安全范围。",
                            kind: .success
                        )
                    }
                }
                }

                CNDetailSection(
                    title: "扫描方式与索引",
                    summary: "普通扫描可复用可靠结果；深度刷新可随时取消",
                    symbol: "arrow.triangle.2.circlepath"
                ) {
                    Text("普通扫描每个顶层项目最多遍历 50 万项，并会明确标出触顶目录；15 分钟内只复用签名未变化且完整度已知的项目。深度刷新会忽略缓存和条目上限，可随时取消。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
            .padding(CNTheme.pagePadding)
            }
        }
        .background { diskKeyboardShortcuts }
        .onAppear {
            consumeRequestedSystemDataSheetIfNeeded()
        }
        .onChange(of: store.requestedShowSystemDataSheet) { _, requested in
            if requested {
                consumeRequestedSystemDataSheetIfNeeded()
            }
        }
        .quickLookSpaceHandler(
            url: focusedPreviewEntry?.url,
            title: focusedPreviewEntry?.name,
            isEnabled: !store.diskShowsSystemData
        )
        .onDisappear {
            QuickLookPreviewController.shared.dismiss(ownerID: previewOwnerID)
        }
    }

    private func consumeRequestedSystemDataSheetIfNeeded() {
        guard store.requestedShowSystemDataSheet else { return }
        store.diskShowsSystemData = true
        DispatchQueue.main.async {
            if store.requestedShowSystemDataSheet {
                store.requestedShowSystemDataSheet = false
            }
        }
    }

    private var diskKeyboardShortcuts: some View {
        ZStack {
            Button("深度刷新") {
                Task { await store.analyze(deepRefresh: true) }
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(store.isWorking)

            Button("聚焦搜索") {
                if taskSection != .overview {
                    taskSection = .overview
                }
                focusSearchRequestCount += 1
            }
            .keyboardShortcut("f", modifiers: .command)
        }
        .frame(width: 0, height: 0)
        .opacity(0.001)
        .accessibilityHidden(true)
    }

    private var taskSwitcher: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                taskPicker
                Text(CNL10n.string(taskHint))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            VStack(alignment: .leading, spacing: 6) {
                taskPicker
                Text(CNL10n.string(taskHint))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var taskPicker: some View {
        CNSegmentedFilterBar(
            items: DiskTaskSection.allCases,
            selection: $taskSection
        ) { section in
            CNL10n.string(section.rawValue)
        }
        .accessibilityHint("切换不会重新扫描或处理任何文件")
    }

    private var taskHint: String {
        switch taskSection {
        case .overview:
            return "按视角找大目录，点一行继续查看。"
        case .decisions:
            return "手动决定保留、稍后或待复核。"
        case .details:
            return "核对账本、变化和空间结构。"
        }
    }

    private var systemDataAction: some View {
        Button {
            store.diskShowsSystemData = true
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "internaldrive.fill")
                    .foregroundStyle(CNTheme.accent)
                Text("系统数据占用清单")
                    .font(.subheadline.weight(.medium))
                Text("缓存、模型、虚拟机与备份")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 38)
        }
        .buttonStyle(.plain)
        .background(CNTheme.surface.opacity(0.52), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(CNTheme.divider.opacity(0.5), lineWidth: 0.5)
        )
        .accessibilityHint("按用途解释系统数据位置与处理影响")
    }

    private var scanModeValue: String {
        if store.diskPartialReport != nil { return CNL10n.string("实时更新") }
        if let coverage = store.diskScanCoverage { return CNL10n.string(coverage.statusLabel) }
        if store.diskScanCacheHitCount > 0 {
            return CNL10n.format("复用 %@ 项", String(describing: store.diskScanCacheHitCount))
        }
        return store.diskScanScannedCount > 0
            ? CNL10n.format("实扫 %@ 项", String(describing: store.diskScanScannedCount))
            : CNL10n.string("完整度待核验")
    }

    private var scanModeDetail: String {
        if let coverage = store.diskScanCoverage {
            let readErrors = coverage.unreadableEntryCount + coverage.rootEnumerationErrorCount
            if coverage.limitedSubtreeCount > 0, readErrors > 0 {
                return CNL10n.format("%@ 个目录触顶 · %@ 项不可读", String(describing: coverage.limitedSubtreeCount), String(describing: readErrors))
            }
            if coverage.limitedSubtreeCount > 0 {
                return CNL10n.format("%@ 个目录触顶", String(describing: coverage.limitedSubtreeCount))
            }
            if readErrors > 0 {
                return CNL10n.format("%@ 项不可读", String(describing: readErrors))
            }
            if coverage.skippedProtectedSubtreeCount > 0 {
                return CNL10n.format("自动跳过 %d 个隐私目录", coverage.skippedProtectedSubtreeCount)
            }
            return CNL10n.format("遍历 %@ 项", String(describing: coverage.visitedEntryCount))
        }
        if let elapsed = store.diskScanElapsedSeconds {
            let mode = store.diskScanCacheHitCount > 0
                ? CNL10n.format("另实扫 %@ 项", String(describing: store.diskScanScannedCount))
                : "未使用缓存"
            return CNL10n.format("%@ 秒 · %@", String(describing: String(format: "%.2f", elapsed)), String(describing: mode))
        }
        return "缓存命中会明确标注"
    }

    @ViewBuilder
    private func capacityMetricCards(_ report: DiskReport) -> some View {
        let classified = MetricCard(
            label: store.diskPartialReport == nil ? "已归类文件" : "已发现文件",
            value: CleanNestFormatting.bytes(report.totalBytes),
            detail: store.diskPartialReport == nil ? "来自文件遍历，不是 APFS 已用" : "扫描进行中，数值仍会变化",
            symbol: "folder",
            tint: CNTheme.accent
        )
        let layer = MetricCard(
            label: "当前层级",
            value: CNL10n.format("%d 项", report.entries.count),
            detail: store.diskPartialReport == nil ? "按占用从大到小排列" : "实时部分结果",
            symbol: "list.bullet.rectangle",
            tint: CNTheme.success
        )
        let status = MetricCard(
            label: "扫描完整度",
            value: scanModeValue,
            detail: scanModeDetail,
            symbol: "checklist.checked",
            tint: store.diskScanCoverage?.hasKnownLimitOrReadGap == true ? CNTheme.warning : CNTheme.cyan
        )

        if let volume = store.diskVolumeSnapshot {
            let purgeable = volume.purgeableDisclosure
            let used = MetricCard(
                label: "APFS 实际已用",
                value: CleanNestFormatting.bytes(volume.usedBytes),
                detail: CNL10n.format("卷总容量 %@", String(describing: CleanNestFormatting.bytes(volume.totalBytes))),
                symbol: "internaldrive.fill",
                tint: CNTheme.mint
            )
            let availableDetail: String = {
                if let purgeable, purgeable.hasSignificantPurgeableDelta {
                    return CNL10n.format("另估可回收 +%@", purgeable.formattedDelta)
                }
                return "由 macOS 卷总账直接读取"
            }()
            let available = MetricCard(
                label: "APFS 实际可用",
                value: CleanNestFormatting.bytes(volume.availableBytes),
                detail: availableDetail,
                symbol: "internaldrive",
                tint: CNTheme.success
            )
            VStack(alignment: .leading, spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { used; available; classified; status }
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        used; available; classified; status
                    }
                }
                if let purgeable, purgeable.hasSignificantPurgeableDelta {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) {
                            Image(systemName: "info.circle")
                                .foregroundStyle(CNTheme.warning)
                            Text(CNL10n.format(
                                "APFS 实际可用 %@ · 另估可回收 +%@（重要用途估算合计 %@）",
                                CleanNestFormatting.bytes(volume.availableBytes),
                                purgeable.formattedDelta,
                                purgeable.formattedImportantUsage
                            ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            Spacer(minLength: 8)
                            StatusPill(
                                text: "系统另估可回收，不保证立即释放",
                                symbol: "exclamationmark.shield",
                                style: .warning
                            )
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Image(systemName: "info.circle")
                                    .foregroundStyle(CNTheme.warning)
                                Text(CNL10n.format(
                                    "APFS 实际可用 %@ · 另估可回收 +%@（重要用途估算合计 %@）",
                                    CleanNestFormatting.bytes(volume.availableBytes),
                                    purgeable.formattedDelta,
                                    purgeable.formattedImportantUsage
                                ))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            }
                            StatusPill(
                                text: "系统另估可回收，不保证立即释放",
                                symbol: "exclamationmark.shield",
                                style: .warning
                            )
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(CNTheme.warning.opacity(0.065), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(CNTheme.warning.opacity(0.18), lineWidth: 0.7)
                    )
                    .accessibilityElement(children: .combine)
                }
            }
        } else {
            HStack(spacing: 12) { classified; layer; status }
        }
    }

    private var pathBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "internaldrive").foregroundStyle(CNTheme.accent)
                ForEach(Array(breadcrumbs.enumerated()), id: \.element.path) { index, item in
                    if index > 0 {
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Button(breadcrumbLabel(item, index: index)) {
                        Task { await store.analyze(item) }
                    }
                    .buttonStyle(.plain)
                    .font(.caption.weight(index == breadcrumbs.count - 1 ? .semibold : .regular))
                    .foregroundStyle(index == breadcrumbs.count - 1 ? .primary : CNTheme.accent)
                    .disabled(index == breadcrumbs.count - 1 || store.isWorking)
                }
                Spacer()
                Button {
                    if let parent = parentFolderURL {
                        Task { await store.analyze(parent) }
                    }
                } label: {
                    Label("上一级", systemImage: "arrow.up")
                }
                .controlSize(.small)
                .disabled(parentFolderURL == nil || store.isWorking)
                .keyboardShortcut(.upArrow, modifiers: .command)
                .help("返回上级文件夹（⌘↑）")
                Button {
                    store.revealInFinder(store.diskRoot)
                } label: {
                    Label("Finder", systemImage: "folder")
                }
                .buttonStyle(.borderless)
                .help(CNL10n.string("在 Finder 中显示"))
                if store.diskRoot != AppStore.startupDiskRoot {
                    Button(store.startupDiskDisplayName) {
                        Task { await store.analyze(AppStore.startupDiskRoot) }
                    }
                    .controlSize(.small)
                    .help("切换到整个启动卷")
                }
                if store.diskRoot != FileManager.default.homeDirectoryForCurrentUser {
                    Button("主目录") {
                        Task { await store.analyze(FileManager.default.homeDirectoryForCurrentUser) }
                    }
                    .controlSize(.small)
                }
            }
            Text(store.diskRoot.path)
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(12)
        .background(CNTheme.surface, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(CNTheme.divider, lineWidth: 0.7))
    }

    private var diskProgressCard: some View {
        SurfaceCard {
            HStack(spacing: 12) {
                StaticBusyIndicator()
                    .controlSize(.small)
                VStack(alignment: .leading, spacing: 4) {
                    if let progress = store.diskEvidenceProgress {
                        Text("正在建立用途与可清理性证据")
                            .font(.subheadline.weight(.semibold))
                        ProgressView(value: progress.fraction)
                        Text(progress.currentName.isEmpty
                            ? "正在汇总文件类型、时间与来源…"
                            : CNL10n.format("正在检查 %@ · %@/%@", String(describing: progress.currentName), String(describing: progress.completed), String(describing: progress.total)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if let progress = store.diskScanProgress {
                        Text("正在计算当前层级 · 已出现的结果可先查看")
                            .font(.subheadline.weight(.semibold))
                        if progress.total > 0 { ProgressView(value: progress.fraction) }
                        Text(progress.currentName.isEmpty
                            ? "正在等待分析引擎返回…"
                            : CNL10n.format("正在分析 %@", String(describing: progress.currentName)) + (progress.total > 0 ? CNL10n.format(" · %@/%@ · 复用 %@ · 实扫 %@", String(describing: progress.completed), String(describing: progress.total), String(describing: progress.cacheHitCount), String(describing: progress.scannedCount)) : ""))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("取消") { store.cancelDiskAnalysis() }
            }
        }
    }

    private var breadcrumbs: [URL] {
        let target = store.diskRoot.standardizedFileURL
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        let targetPath = target.path
        let base: URL
        if targetPath == home.path || targetPath.hasPrefix(home.path + "/") {
            base = home
        } else {
            base = URL(fileURLWithPath: "/", isDirectory: true)
        }
        if target.path == base.path { return [base] }
        let relative = String(target.path.dropFirst(base.path == "/" ? 1 : base.path.count + 1))
        var result = [base]
        var current = base
        for component in relative.split(separator: "/") {
            current.appendPathComponent(String(component), isDirectory: true)
            result.append(current)
        }
        return result
    }

    private var currentDiskTargetDisplayName: String {
        let target = store.diskRoot.standardizedFileURL
        if target == AppStore.startupDiskRoot {
            return store.startupDiskDisplayName
        }
        if target == FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL {
            return CNL10n.string("主目录")
        }
        let name = target.lastPathComponent
        return name.isEmpty ? target.path : name
    }

    private var emptyTargetDetail: String {
        let target = store.diskRoot.standardizedFileURL
        if target == AppStore.startupDiskRoot {
            return CNL10n.format("默认分析启动卷 %@。如果只想快速查看个人文件，可切换到主目录；也可选择项目文件夹或外接磁盘。", store.startupDiskDisplayName)
        }
        return CNL10n.format("当前目标为 %@（%@）。点击下方按钮开始只读分析，或从路径栏切换到其他位置。", currentDiskTargetDisplayName, target.path)
    }

    private func breadcrumbLabel(_ url: URL, index: Int) -> String {
        if index == 0, url.standardizedFileURL == FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL {
            return CNL10n.string("主目录")
        }
        if url.path == "/" { return store.startupDiskDisplayName }
        return url.lastPathComponent
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = CNL10n.string("选择要分析的文件夹")
        panel.prompt = CNL10n.string("分析此文件夹")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = store.diskRoot
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await store.analyze(url) }
    }
}

private struct DiskCapacityTruthCard: View {
    @EnvironmentObject private var store: AppStore
    let report: DiskReport

    private var reconciliation: DiskCapacityReconciliation? {
        store.diskCapacityReconciliation
    }

    var body: some View {
        SurfaceCard(
            title: "磁盘总账与文件归类",
            symbol: "equal.circle",
            prominence: .prominent,
            tint: CNTheme.mint
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    CNIconTile(symbol: "internaldrive.fill", tint: CNTheme.mint, size: 42)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(accountingHeadline)
                            .font(.title3.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        Text(accountingExplanation)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 12)
                    StatusPill(
                        text: coveragePillText,
                        symbol: coverageHasGap ? "exclamationmark.triangle" : "checkmark.circle",
                        style: coverageHasGap ? .warning : .success
                    )
                }

                if let reconciliation,
                   let difference = reconciliation.accountingDifferenceBytes {
                    VStack(alignment: .leading, spacing: 8) {
                        accountingBar(reconciliation)
                        HStack {
                            Label(
                                CNL10n.format("APFS 已用 %@", String(describing: CleanNestFormatting.bytes(reconciliation.volume.usedBytes))),
                                systemImage: "internaldrive.fill"
                            )
                            Spacer()
                            Label(
                                CNL10n.format("文件已归类 %@", String(describing: CleanNestFormatting.bytes(reconciliation.classifiedBytes))),
                                systemImage: "folder.fill"
                            )
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)

                        if difference > 0 {
                            InlineBanner(
                                title: CNL10n.format("还有 %@ 未被文件遍历解释", String(describing: CleanNestFormatting.bytes(difference))),
                                detail: "这不是“可清理空间”。它可能包含 APFS 快照、Preboot/Recovery/VM 等同容器卷、受保护目录、触及条目上限的目录、系统保留，以及克隆或硬链接造成的账本差异。",
                                kind: .warning
                            )
                        } else if difference < 0 {
                            InlineBanner(
                                title: CNL10n.format("文件分配块合计比 APFS 物理已用多 %@", String(describing: CleanNestFormatting.bytes(abs(difference)))),
                                detail: "APFS 克隆、硬链接或 firmlink 可能让多个路径引用同一批物理块。文件求和不能替代卷总账。",
                                kind: .info
                            )
                        }
                    }
                } else {
                    InlineBanner(
                        title: "当前只分析所选文件夹",
                        detail: CNL10n.format("%@ 不是卷根目录，因此只显示这里已归类的文件；不会拿它与整块磁盘已用空间制造虚假的“缺口”。", String(describing: report.root.path)),
                        kind: .info
                    )
                }

                if let coverage = store.diskScanCoverage {
                    coverageFacts(coverage)
                    HStack(spacing: 8) {
                        if coverage.limitedSubtreeCount > 0 || coverage.unknownCachedSubtreeCount > 0 {
                            Button {
                                Task { await store.analyze(deepRefresh: true) }
                            } label: {
                                Label("深度重扫，不设条目上限", systemImage: "arrow.triangle.2.circlepath")
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(store.isWorking)
                        }
                        if coverage.unreadableEntryCount + coverage.rootEnumerationErrorCount > 0 {
                            Button("检查文件访问") {
                                store.openSettings(.scanAndPrivacy)
                            }
                        }
                        Spacer()
                        Text("仍保持只读，不会把差额当成垃圾")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(CNL10n.format("磁盘总账与文件归类。%@。%@", accountingHeadline, accountingExplanation))
    }

    private var coverageHasGap: Bool {
        store.diskScanCoverage?.hasKnownLimitOrReadGap ?? true
    }

    private var coveragePillText: String {
        store.diskScanCoverage?.statusLabel ?? "完整度未知"
    }

    private var accountingHeadline: String {
        guard let reconciliation,
              let difference = reconciliation.accountingDifferenceBytes else {
            return "文件夹归类与整卷空间是两套数字"
        }
        if difference >= 0 {
            return CNL10n.format("%@ 已归类；不是磁盘总占用", String(describing: CleanNestFormatting.bytes(report.totalBytes)))
        }
        return "文件路径求和与 APFS 物理账本存在重叠"
    }

    private var accountingExplanation: String {
        guard let volume = store.diskVolumeSnapshot else {
            return "CleanNest 目前只有文件遍历结果，无法读取这个位置所在卷的容量总账。"
        }
        if volume.selectedRootIsVolumeRoot {
            return CNL10n.format("macOS 报告 %@ 实际已用 %@、实际可用 %@；CleanNest 另行解释能遍历到的文件。", String(describing: volume.volumeName), String(describing: CleanNestFormatting.bytes(volume.usedBytes)), String(describing: CleanNestFormatting.bytes(volume.availableBytes)))
        }
        return CNL10n.format("所在卷实际已用 %@、可用 %@；当前所选文件夹只占其中一部分。", String(describing: CleanNestFormatting.bytes(volume.usedBytes)), String(describing: CleanNestFormatting.bytes(volume.availableBytes)))
    }

    private func accountingBar(_ value: DiskCapacityReconciliation) -> some View {
        GeometryReader { proxy in
            let usedWidth = proxy.size.width
            let classifiedShare = min(1, max(0, value.classifiedShareOfUsed ?? 0))
            ZStack(alignment: .leading) {
                Capsule().fill(CNTheme.mint.opacity(0.18))
                Capsule()
                    .fill(CNTheme.accent.opacity(0.82))
                    .frame(width: usedWidth * classifiedShare)
            }
        }
        .frame(height: 10)
        .accessibilityLabel(CNL10n.format("APFS 已用空间中，文件遍历已归类约 %d 百分比", Int(min(1, max(0, value.classifiedShareOfUsed ?? 0)) * 100)))
    }

    private func coverageFacts(_ coverage: DiskScanCoverage) -> some View {
        let readErrors = coverage.rootEnumerationErrorCount + coverage.unreadableEntryCount
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                StatusPill(text: CNL10n.format("遍历 %@ 项", String(describing: coverage.visitedEntryCount)), symbol: "doc.text.magnifyingglass", style: .neutral)
                StatusPill(text: CNL10n.format("文件 %@ 个", String(describing: coverage.regularFileCount)), symbol: "doc", style: .neutral)
                StatusPill(text: CNL10n.format("隐藏顶层 %@ 项", String(describing: coverage.hiddenTopLevelEntryCount)), symbol: "eye.slash", style: .neutral)
                if coverage.limitedSubtreeCount > 0 {
                    StatusPill(text: CNL10n.format("%@ 个目录触顶", String(describing: coverage.limitedSubtreeCount)), symbol: "exclamationmark.triangle", style: .warning)
                }
                if readErrors > 0 {
                    StatusPill(text: CNL10n.format("%@ 项不可读", String(describing: readErrors)), symbol: "lock", style: .warning)
                }
                if coverage.crossVolumeEntryCount > 0 {
                    StatusPill(text: CNL10n.format("跳过 %@ 个其他卷入口", String(describing: coverage.crossVolumeEntryCount)), symbol: "externaldrive", style: .neutral)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    StatusPill(text: CNL10n.format("遍历 %@ 项", String(describing: coverage.visitedEntryCount)), symbol: "doc.text.magnifyingglass", style: .neutral)
                    StatusPill(text: CNL10n.format("文件 %@ 个", String(describing: coverage.regularFileCount)), symbol: "doc", style: .neutral)
                }
                HStack(spacing: 8) {
                    if coverage.limitedSubtreeCount > 0 {
                        StatusPill(text: CNL10n.format("%@ 个目录触顶", String(describing: coverage.limitedSubtreeCount)), symbol: "exclamationmark.triangle", style: .warning)
                    }
                    if readErrors > 0 {
                        StatusPill(text: CNL10n.format("%@ 项不可读", String(describing: readErrors)), symbol: "lock", style: .warning)
                    }
                }
            }
        }
    }
}

private struct DiskGrowthComparisonCard: View {
    @EnvironmentObject private var store: AppStore
    let report: DiskReport

    private struct Change: Identifiable {
        enum Kind { case grown, shrunk, added, removed }
        let id: String
        let name: String
        let bytes: Int64
        let kind: Kind
    }

    private var comparisonIsReliable: Bool {
        guard let coverage = store.diskScanCoverage else { return false }
        return !coverage.hasKnownLimitOrReadGap
    }

    private var changes: [Change] {
        guard comparisonIsReliable,
              let current = store.diskEvidenceReport,
              let previous = store.diskPreviousEvidenceReport else { return [] }
        let previousByID = Dictionary(
            previous.entries.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let currentIDs = Set(current.entries.map(\.id))
        var values = current.entries.compactMap { entry -> Change? in
            guard let old = previousByID[entry.id] else {
                return Change(id: entry.id, name: entry.name, bytes: entry.allocatedBytes, kind: .added)
            }
            let delta = entry.allocatedBytes - old.allocatedBytes
            guard delta != 0 else { return nil }
            return Change(
                id: entry.id,
                name: entry.name,
                bytes: abs(delta),
                kind: delta > 0 ? .grown : .shrunk
            )
        }
        values += previous.entries.compactMap { entry in
            guard !currentIDs.contains(entry.id) else { return nil }
            return Change(id: entry.id, name: entry.name, bytes: entry.allocatedBytes, kind: .removed)
        }
        return values.sorted {
            if $0.bytes == $1.bytes { return $0.name < $1.name }
            return $0.bytes > $1.bytes
        }
    }

    var body: some View {
        SurfaceCard(title: "与上次完整扫描相比", symbol: "clock.arrow.2.circlepath") {
            if store.diskScanCoverage?.hasKnownLimitOrReadGap == true {
                InlineBanner(
                    title: "本次不生成增长结论",
                    detail: "本次扫描触及条目上限、存在不可读项目或复用了完整度未知的旧索引。CleanNest 保留上次可靠基线，不用不完整数字制造“突然增长”。",
                    kind: .warning
                )
            } else if let previous = store.diskPreviousEvidenceReport,
                      let previousBytes = store.diskPreviousClassifiedBytes {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(netChangeText(previousBytes: previousBytes))
                                .font(.title3.weight(.semibold))
                            Text(CNL10n.format("基线：%@ · 只比较同一根目录的两次可靠结果", previous.generatedAt.formatted(date: .abbreviated, time: .shortened)))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        StatusPill(text: "不完整扫描不入账", symbol: "checkmark.shield", style: .success)
                    }

                    if changes.isEmpty {
                        Text("前 16 个证据目录没有可见变化。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 10)], spacing: 10) {
                            ForEach(changes.prefix(8)) { change in
                                changeTile(change)
                            }
                        }
                    }
                }
            } else {
                InlineBanner(
                    title: "这次先建立可靠基线",
                    detail: "完成下一次同一根目录的可靠扫描后，这里会显示新出现、增长、缩小和消失的目录。只保留最近两次本机聚合快照，不保存文件内容。",
                    kind: .info
                )
            }
        }
    }

    private func netChangeText(previousBytes: Int64) -> String {
        let delta = report.totalBytes - previousBytes
        if delta > 0 { return CNL10n.format("已归类文件净增加 %@", String(describing: CleanNestFormatting.bytes(delta))) }
        if delta < 0 { return CNL10n.format("已归类文件净减少 %@", String(describing: CleanNestFormatting.bytes(abs(delta)))) }
        return "已归类文件总量没有变化"
    }

    private func changeTile(_ change: Change) -> some View {
        let presentation = changePresentation(change.kind)
        return HStack(spacing: 10) {
            CNIconTile(symbol: presentation.symbol, tint: presentation.tint, size: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(change.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("\(presentation.label) \(CleanNestFormatting.bytes(change.bytes))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(presentation.tint)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(presentation.tint.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
    }

    private func changePresentation(_ kind: Change.Kind) -> (label: String, symbol: String, tint: Color) {
        switch kind {
        case .grown: return ("增长", "arrow.up.right", CNTheme.warning)
        case .shrunk: return ("缩小", "arrow.down.right", CNTheme.success)
        case .added: return ("新出现", "plus.circle", CNTheme.accent)
        case .removed: return ("已消失", "minus.circle", CNTheme.mint)
        }
    }
}

/// Secondary evidence belongs behind an explicit task choice so the primary space list
/// remains readable. The accounting card stays visible because it can contain coverage
/// warnings that materially change how a user interprets the numbers.
private struct DiskDetailsWorkspace: View {
    @EnvironmentObject private var store: AppStore
    let report: DiskReport

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if store.diskPartialReport == nil {
                DiskCapacityTruthCard(report: report)
                APFSDiagnosticsCard(diskReport: report)

                CNDetailSection(
                    title: "与上次扫描相比",
                    summary: "仅在同一目录、两次可靠扫描之间比较",
                    symbol: "clock.arrow.2.circlepath"
                ) {
                    DiskGrowthComparisonCard(report: report)
                }

                CNDetailSection(
                    title: "本机模型解读",
                    summary: "只在已配置并完成分析后显示；不上传文件内容",
                    symbol: "brain.head.profile"
                ) {
                    DiskAIInsightCard()
                }
            } else {
                InlineBanner(
                    title: "核对详情会等这次分析完成",
                    detail: "账本差额、增长比较和结构图都需要完整扫描，避免把仍在变化的部分结果当成结论。你可以继续在“先看空间”查看已出现的目录，或取消并保留上一次完整结果。",
                    kind: .info
                )
            }
        }
    }
}

private enum DiskDecisionFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case review = "待复核"
    case ownerApp = "App 内管理"
    case keep = "保留"
    case manual = "我的决定"

    var id: String { rawValue }
}

private enum DiskDecisionChoice: String, CaseIterable, Identifiable {
    case followSystem
    case reviewForCleanup
    case keep
    case decideLater

    var id: String { rawValue }

    init(_ decision: DiskManualDecision?) {
        switch decision {
        case .reviewForCleanup: self = .reviewForCleanup
        case .keep: self = .keep
        case .decideLater: self = .decideLater
        case nil: self = .followSystem
        }
    }

    var manualDecision: DiskManualDecision? {
        switch self {
        case .followSystem: return nil
        case .reviewForCleanup: return .reviewForCleanup
        case .keep: return .keep
        case .decideLater: return .decideLater
        }
    }

    var label: String {
        switch self {
        case .followSystem: return "跟随建议"
        case .reviewForCleanup: return "待清理复核"
        case .keep: return "保留"
        case .decideLater: return "稍后处理"
        }
    }
}

private struct DiskDecisionItem: Identifiable {
    let entry: DiskEntry
    let evidence: DiskEvidenceEntry
    var id: String { entry.id }
}

private struct DiskDecisionCenter: View {
    @EnvironmentObject private var store: AppStore
    let report: DiskReport
    let onFocusPreview: (DiskEntry?) -> Void
    let onQuickLook: (DiskEntry) -> Void
    @State private var filter: DiskDecisionFilter = .all
    @State private var selectedID: String?

    private func makeItems() -> [DiskDecisionItem] {
        report.entries.compactMap { entry in
            guard let evidence = store.diskEvidence(for: entry) else { return nil }
            return DiskDecisionItem(entry: entry, evidence: evidence)
        }
    }

    private func filteredItems(from allItems: [DiskDecisionItem]) -> [DiskDecisionItem] {
        allItems.filter { item in
            let manual = store.manualDiskDecision(for: item.evidence)
            switch filter {
            case .all:
                return true
            case .review:
                if manual == .reviewForCleanup { return true }
                guard manual == nil else { return false }
                return [.reviewCandidate, .inspectFurther].contains(item.evidence.cleanupDecision.disposition)
            case .ownerApp:
                guard manual == nil else { return false }
                return item.evidence.cleanupDecision.disposition == .manageInOwnerApp
            case .keep:
                return manual == .keep
                    || (manual == nil && item.evidence.cleanupDecision.disposition == .keep)
            case .manual:
                return manual != nil
            }
        }
    }

    private func resolveSelectedItem(
        in allItems: [DiskDecisionItem],
        filtered: [DiskDecisionItem]
    ) -> DiskDecisionItem? {
        if let selectedID, let item = allItems.first(where: { $0.id == selectedID }) {
            return item
        }
        return filtered.first ?? allItems.first
    }

    var body: some View {
        let allItems = makeItems()
        let visibleItems = filteredItems(from: allItems)
        let currentSelectedItem = resolveSelectedItem(in: allItems, filtered: visibleItems)
        return SurfaceCard(
            title: "清理决策中心",
            symbol: "scope",
            prominence: .prominent,
            tint: CNTheme.cyan
        ) {
            VStack(alignment: .leading, spacing: 16) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 12) {
                        decisionIntroduction
                        Spacer()
                        decisionFilter
                            .frame(width: 520)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        decisionIntroduction
                        decisionFilter
                    }
                }

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 16) {
                        decisionList(filtered: visibleItems, selected: currentSelectedItem)
                            .frame(width: 300)
                        if let currentSelectedItem {
                            decisionDetail(currentSelectedItem)
                                .frame(minWidth: 460, maxWidth: .infinity, alignment: .topLeading)
                        }
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        decisionList(filtered: visibleItems, selected: currentSelectedItem)
                        if let currentSelectedItem { decisionDetail(currentSelectedItem) }
                    }
                }
            }
        }
        .onAppear {
            if selectedID == nil { selectedID = visibleItems.first?.id ?? allItems.first?.id }
            if let current = currentSelectedItem, !current.entry.isDirectory {
                onFocusPreview(current.entry)
            }
        }
        .onChange(of: selectedID) { _, newValue in
            let current = allItems.first(where: { $0.id == newValue })
            onFocusPreview(current?.entry.isDirectory == false ? current?.entry : nil)
        }
        .onChange(of: filter) {
            let refreshed = filteredItems(from: makeItems())
            if let selectedID, refreshed.contains(where: { $0.id == selectedID }) { return }
            selectedID = refreshed.first?.id
        }
    }

    private var decisionIntroduction: some View {
        Text("系统先给出确定性证据；你可以手动改为待复核、保留或稍后处理。模型和手动选择都不能突破安全边界。")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var decisionFilter: some View {
        CNSegmentedFilterBar(
            items: DiskDecisionFilter.allCases,
            selection: $filter
        ) { value in
            CNL10n.string(value.rawValue)
        }
        .accessibilityLabel("决策筛选")
    }

    private func decisionList(
        filtered: [DiskDecisionItem],
        selected: DiskDecisionItem?
    ) -> some View {
        LazyVStack(spacing: 0) {
            if filtered.isEmpty {
                Text("这个筛选下没有项目。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                ForEach(Array(filtered.enumerated()), id: \.element.id) { index, item in
                    decisionRow(item, isSelected: selected?.id == item.id)
                    if index < filtered.count - 1 { Divider().padding(.leading, 40) }
                }
            }
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .stroke(Color.white.opacity(0.09), lineWidth: 0.7)
        )
    }

    private func decisionRow(_ item: DiskDecisionItem, isSelected selected: Bool) -> some View {
        let decision = item.evidence.cleanupDecision
        let manual = store.manualDiskDecision(for: item.evidence)
        return Button {
            selectedID = item.id
        } label: {
            HStack(spacing: 10) {
                Image(systemName: rowSymbol(manual: manual, system: decision.disposition))
                    .foregroundStyle(rowTint(manual: manual, system: decision.disposition))
                    .frame(width: 28, height: 28)
                    .background(
                        rowTint(manual: manual, system: decision.disposition).opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 8)
                    )
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.entry.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(CNL10n.string(rowHeadline(manual: manual, system: decision)))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(CleanNestFormatting.bytes(item.entry.bytes))
                    .font(.caption.weight(.semibold))
                    .monospacedMetric()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(selected ? CNTheme.accent.opacity(0.10) : Color.clear)
        .accessibilityLabel("\(item.entry.name)，\(rowHeadline(manual: manual, system: decision))，\(CleanNestFormatting.bytes(item.entry.bytes))")
    }

    @State private var resolvedOwner: String?

    private func decisionDetail(_ item: DiskDecisionItem) -> some View {
        let decision = item.evidence.cleanupDecision
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                CNIconTile(
                    symbol: dispositionSymbol(decision.disposition),
                    tint: dispositionTint(decision.disposition),
                    size: 42
                )
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.entry.name)
                        .font(.title3.weight(.semibold))
                        .lineLimit(1)
                    Text(decision.headline)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(dispositionTint(decision.disposition))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    StatusPill(
                        text: CNL10n.format(
                            "系统建议 · %@",
                            CNL10n.string(confidenceLabel(decision.confidence))
                        ),
                        symbol: "checkmark.seal",
                        style: decision.confidence == .high ? .success : (decision.confidence == .medium ? .warning : .neutral)
                    )
                    if store.manualDiskDecision(for: item.evidence) != nil {
                        StatusPill(text: "已手动调整", symbol: "hand.tap", style: .neutral)
                    }
                }
            }

            manualDecisionControl(item)

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    decisionFact("用途", item.evidence.purpose, symbol: "questionmark.folder")
                    decisionFact("为何变大", decision.whyLarge, symbol: "arrow.up.right")
                }
                VStack(alignment: .leading, spacing: 10) {
                    decisionFact("用途", item.evidence.purpose, symbol: "questionmark.folder")
                    decisionFact("为何变大", decision.whyLarge, symbol: "arrow.up.right")
                }
            }
            decisionFact("处理影响", decision.impact, symbol: "exclamationmark.shield")
            decisionFact("可恢复性", decision.recovery, symbol: "arrow.uturn.backward.circle")
            decisionFact("下一步", decision.nextStep, symbol: "arrow.right.circle")

            DisclosureGroup(CNL10n.format("查看本机证据（%@）", String(describing: decision.evidence.count))) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(decision.evidence, id: \.self) { signal in
                        Label(signal, systemImage: "checkmark.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 7)
            }
            .font(.caption.weight(.medium))

            HStack(spacing: 8) {
                if item.entry.isDirectory {
                    Button {
                        Task { await store.analyze(item.entry.url) }
                    } label: {
                        Label("进入下一层", systemImage: "arrow.right")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isWorking)
                } else {
                    Button {
                        onQuickLook(item.entry)
                    } label: {
                        Label("快速查看", systemImage: "eye")
                    }
                    .help(CNL10n.string("快速查看（空格）"))
                }
                Button {
                    store.revealInFinder(item.entry.url)
                } label: {
                    Label("在 Finder 中确认", systemImage: "folder")
                }
                if let owner = item.evidence.likelyOwner, owner == resolvedOwner {
                    Button {
                        Task { await store.openDiskOwnerApplication(for: item.evidence) }
                    } label: {
                        Label("在所属 App 管理", systemImage: "app.badge")
                    }
                }
                if store.manualDiskDecision(for: item.evidence) == .reviewForCleanup {
                    Button {
                        store.selection = .cleanup
                    } label: {
                        Label("前往安全清理页", systemImage: "trash.slash")
                    }
                }
                Spacer()
                StatusPill(text: "不自动删除", symbol: "lock.shield", style: .success)
            }
        }
        .padding(17)
        .background(
            LinearGradient(
                colors: [dispositionTint(decision.disposition).opacity(0.11), Color.clear],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(dispositionTint(decision.disposition).opacity(0.16), lineWidth: 0.7)
        )
        .task(id: item.evidence.likelyOwner) {
            let url = await store.diskOwnerApplicationURL(for: item.evidence)
            if !Task.isCancelled { resolvedOwner = url == nil ? nil : item.evidence.likelyOwner }
        }
    }

    private func manualDecisionControl(_ item: DiskDecisionItem) -> some View {
        let canReview = store.canMarkForCleanupReview(item.evidence)
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label("你的决定", systemImage: "hand.tap")
                    .font(.caption.weight(.semibold))
                Spacer()
                Text("保存在本机")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Picker("你的决定", selection: manualDecisionBinding(for: item)) {
                ForEach(DiskDecisionChoice.allCases) { choice in
                    Text(CNL10n.string(choice.label))
                        .tag(choice)
                        .disabled(choice == .reviewForCleanup && !canReview)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .tint(nil)

            Text(CNL10n.string(canReview
                ? "“待清理复核”会把它保留在待复核列表，但不会自动勾选或删除；实际处理仍需进入安全清理页再次确认。"
                : "此项目受保护、风险较高或应由所属 App 管理，因此不能标为待清理；你仍可选择保留、稍后处理或跟随系统。"))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .background(CNTheme.accent.opacity(0.075), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(CNTheme.accent.opacity(0.14), lineWidth: 0.7)
        )
    }

    private func manualDecisionBinding(for item: DiskDecisionItem) -> Binding<DiskDecisionChoice> {
        Binding(
            get: { DiskDecisionChoice(store.manualDiskDecision(for: item.evidence)) },
            set: { choice in
                store.setManualDiskDecision(choice.manualDecision, for: item.evidence)
            }
        )
    }

    private func rowHeadline(
        manual: DiskManualDecision?,
        system: DiskCleanupDecision
    ) -> String {
        switch manual {
        case .reviewForCleanup: return "你的决定：待清理复核"
        case .keep: return "你的决定：保留"
        case .decideLater: return "你的决定：稍后处理"
        case nil: return system.headline
        }
    }

    private func rowSymbol(
        manual: DiskManualDecision?,
        system: DiskCleanupDisposition
    ) -> String {
        switch manual {
        case .reviewForCleanup: return "checkmark.shield"
        case .keep: return "hand.raised.fill"
        case .decideLater: return "clock"
        case nil: return dispositionSymbol(system)
        }
    }

    private func rowTint(
        manual: DiskManualDecision?,
        system: DiskCleanupDisposition
    ) -> Color {
        switch manual {
        case .reviewForCleanup: return CNTheme.success
        case .keep: return CNTheme.accent
        case .decideLater: return CNTheme.warning
        case nil: return dispositionTint(system)
        }
    }

    private func decisionFact(_ title: String, _ detail: String, symbol: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(CNTheme.accent)
                .frame(width: 18)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.caption.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func dispositionSymbol(_ disposition: DiskCleanupDisposition) -> String {
        switch disposition {
        case .reviewCandidate: return "checkmark.shield"
        case .inspectFurther: return "arrow.down.right.and.arrow.up.left"
        case .manageInOwnerApp: return "app.badge"
        case .keep: return "lock.shield"
        }
    }

    private func dispositionTint(_ disposition: DiskCleanupDisposition) -> Color {
        switch disposition {
        case .reviewCandidate: return CNTheme.success
        case .inspectFurther: return CNTheme.warning
        case .manageInOwnerApp: return CNTheme.mint
        case .keep: return CNTheme.danger
        }
    }

    private func confidenceLabel(_ confidence: DiskDecisionConfidence) -> String {
        switch confidence {
        case .high: return "高证据"
        case .medium: return "中等证据"
        case .low: return "证据不足"
        }
    }
}

private struct DiskTreemapView: View {
    @EnvironmentObject private var store: AppStore
    let report: DiskReport
    @Binding var isExpanded: Bool
    @Binding var colorMode: TreemapColorMode
    let onFocusPreview: (DiskEntry?) -> Void
    let onQuickLook: (DiskEntry) -> Void

    private var entriesByID: [String: DiskEntry] {
        Dictionary(report.entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    var body: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Button {
                        staticUpdate {
                            isExpanded.toggle()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 14)
                            CNIconTile(symbol: "square.grid.3x3.fill", tint: CNTheme.accent, size: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("空间地图")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.primary)
                                Text("面积代表占用大小；点击文件夹下钻浏览，全程只读")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(CNL10n.string(isExpanded ? "收起空间地图" : "展开空间地图"))

                    Spacer(minLength: 10)

                    if isExpanded {
                        CNSegmentedFilterBar(
                            items: TreemapColorMode.allCases,
                            selection: $colorMode
                        ) { mode in
                            CNL10n.string(mode.rawValue)
                        }
                    }

                    StatusPill(text: "只读浏览", symbol: "lock.shield", style: .success)
                }

                if isExpanded {
                    GeometryReader { proxy in
                        let renderable = TreemapLayout.renderableLayout(
                            items: report.entries.map {
                                TreemapItem(id: $0.id, weight: Double(max(0, $0.bytes)))
                            },
                            in: CGRect(origin: .zero, size: proxy.size),
                            minimumTileExtent: TreemapRenderableLayout.defaultMinimumTileExtent,
                            inset: TreemapRenderableLayout.defaultInset
                        )
                        ZStack(alignment: .topLeading) {
                            ForEach(renderable.visiblePlacements) { placement in
                                if let entry = entriesByID[placement.id] {
                                    treemapTile(entry, placement: placement)
                                }
                            }
                            if let aggregated = renderable.aggregatedPlacement,
                               renderable.hiddenCount > 0 {
                                aggregatedTreemapTile(
                                    placement: aggregated,
                                    hiddenCount: renderable.hiddenCount,
                                    hiddenBytes: Int64(renderable.hiddenWeight.rounded())
                                )
                            }
                        }
                    }
                    .frame(height: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(CNTheme.divider, lineWidth: 0.7))

                    if colorMode == .category {
                        HStack(spacing: 12) {
                            legend("可再生成", color: CNTheme.accent)
                            legend("需逐项确认", color: CNTheme.warning)
                            legend("用户内容", color: CNTheme.cyan)
                            legend("受保护/未知", color: Color(red: 0.24, green: 0.31, blue: 0.42))
                        }
                    } else {
                        HStack(spacing: 12) {
                            legend("30 天内活跃", color: CNTheme.accent)
                            legend("30–90 天", color: CNTheme.cyan)
                            legend("90 天–1 年", color: CNTheme.warning)
                            legend("超过 1 年", color: CNTheme.mint)
                            legend("时间未知", color: Color.secondary)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func treemapTile(_ entry: DiskEntry, placement: TreemapPlacement) -> some View {
        let rect = placement.rect.insetBy(
            dx: TreemapRenderableLayout.defaultInset,
            dy: TreemapRenderableLayout.defaultInset
        )
        if !rect.isNull,
           rect.origin.x.isFinite,
           rect.origin.y.isFinite,
           rect.width.isFinite,
           rect.height.isFinite,
           rect.width >= 1,
           rect.height >= 1 {
            let evidence = store.diskEvidence(for: entry)
            let staleness = TreemapStalenessBand.classify(
                evidence: evidence,
                entryModifiedAt: entry.modifiedAt
            )
            let tileColor = tileTint(entry: entry, evidence: evidence, staleness: staleness)
            let helpDetail = colorMode == .stalenessAge
                ? "\(entry.name) · \(CleanNestFormatting.bytes(entry.bytes)) · \(CNL10n.string(staleness.displayName))"
                : "\(entry.name) · \(CleanNestFormatting.bytes(entry.bytes))"
            Button {
                if entry.isDirectory {
                    Task { await store.analyze(entry.url) }
                } else {
                    onQuickLook(entry)
                }
            } label: {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: min(8, max(3, rect.width / 10)))
                        .fill(tileColor.opacity(0.80))
                    if rect.width > 64, rect.height > 38 {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.name)
                                .font(.caption.weight(.semibold))
                                .lineLimit(rect.height > 70 ? 2 : 1)
                            Text(CleanNestFormatting.bytes(entry.bytes))
                                .font(.caption2.monospacedDigit())
                                .opacity(0.84)
                        }
                        .foregroundStyle(.white)
                        .padding(7)
                    }
                }
            }
            .buttonStyle(.plain)
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
            .onHover { hovering in
                if hovering, !entry.isDirectory {
                    onFocusPreview(entry)
                }
            }
            .help(helpDetail)
            .accessibilityLabel(CNL10n.format("%@，%@", entry.name, CleanNestFormatting.bytes(entry.bytes)))
            .disabled(store.isWorking)
            .contextMenu {
                if !entry.isDirectory {
                    Button("快速查看") { onQuickLook(entry) }
                }
                Button("在 Finder 中显示") { store.revealInFinder(entry.url) }
                if entry.isDirectory {
                    Button("进入此文件夹") { Task { await store.analyze(entry.url) } }
                }
            }
        }
    }

    @ViewBuilder
    private func aggregatedTreemapTile(
        placement: TreemapPlacement,
        hiddenCount: Int,
        hiddenBytes: Int64
    ) -> some View {
        let rect = placement.rect.insetBy(
            dx: TreemapRenderableLayout.defaultInset,
            dy: TreemapRenderableLayout.defaultInset
        )
        if !rect.isNull,
           rect.origin.x.isFinite,
           rect.origin.y.isFinite,
           rect.width.isFinite,
           rect.height.isFinite,
           rect.width >= 1,
           rect.height >= 1 {
            let label = CNL10n.format("其他 %d 项", hiddenCount)
            let sizeText = CleanNestFormatting.bytes(hiddenBytes)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: min(8, max(3, rect.width / 10)))
                    .fill(Color.secondary.opacity(0.55))
                if rect.width > 64, rect.height > 38 {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Text(sizeText)
                            .font(.caption2.monospacedDigit())
                            .opacity(0.84)
                    }
                    .foregroundStyle(.white)
                    .padding(7)
                }
            }
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
            .help(CNL10n.format("%@ · %@（请在下方清单中查看明细）", label, sizeText))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(CNL10n.format("%@，%@", label, sizeText))
        }
    }

    private func tileTint(
        entry: DiskEntry,
        evidence: DiskEvidenceEntry?,
        staleness: TreemapStalenessBand
    ) -> Color {
        switch colorMode {
        case .category:
            return categoryColor(for: entry, evidence: evidence)
        case .stalenessAge:
            return stalenessColor(for: staleness)
        }
    }

    private func categoryColor(for entry: DiskEntry, evidence: DiskEvidenceEntry?) -> Color {
        let category = evidence?.category
            ?? DiskAISafetyPolicy.policy(
                for: entry.url,
                homeDirectory: FileManager.default.homeDirectoryForCurrentUser
            ).category
        switch category {
        case .cache, .developerArtifacts, .packageManagerData:
            return CNTheme.accent
        case .logs, .installerOrArchive:
            return CNTheme.warning
        case .userContent, .cloudDocuments:
            return CNTheme.cyan
        case .appSandboxData, .appSupportData, .systemData, .unknown:
            return Color(red: 0.24, green: 0.31, blue: 0.42)
        }
    }

    private func stalenessColor(for band: TreemapStalenessBand) -> Color {
        switch band {
        case .activeRecent: return CNTheme.accent
        case .moderate: return CNTheme.cyan
        case .stale: return CNTheme.warning
        case .dormant: return CNTheme.mint
        case .unknown: return Color.secondary
        }
    }

    private func legend(_ title: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(CNL10n.string(title)).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

private struct DiskAIInsightCard: View {
    @EnvironmentObject private var store: AppStore
    @State private var cautionsExpanded = false

    var body: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "brain.head.profile")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(CNTheme.accent)
                        .frame(width: 38, height: 38)
                        .background(CNTheme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("本机 AI 深度解读")
                            .font(.headline)
                        Text("内置引擎通过独立扫描服务读取最大的 4 个目录的直接子项，再由你选择的本机模型判断用途、风险和查看优先级。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 12)
                    if store.localAIIsReady {
                        StatusPill(text: store.localAIModelDisplayName, symbol: "cpu", style: .success)
                    }
                    actionView
                }

                InlineBanner(
                    title: "只读元数据分析",
                    detail: "不读取文件内容，不会勾选或删除项目。高风险目录只能解释用途，并引导你进入下一层或在所属 App 内管理。",
                    kind: .success
                )

                content
            }
        }
    }

    @ViewBuilder
    private var actionView: some View {
        if store.diskAIPhase.isBusy || store.isWorking {
            StaticBusyIndicator().controlSize(.small)
        } else if store.currentDiskTraversalIsBlocked {
            Button("前往设置页") { store.openSettings(.scanAndPrivacy) }
        } else if store.localAIIsReady {
            Button(store.diskAIAnalysis == nil ? "AI 深度分析" : "重新深度分析") {
                Task { await store.analyzeDiskWithLocalAI() }
            }
            .buttonStyle(.borderedProminent)
        } else if store.localAIServiceState.isBusy {
            StaticBusyIndicator().controlSize(.small)
        } else {
            Button("在设置中连接") { store.openSettings(.localAI) }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch store.diskAIPhase {
        case .collecting:
            Label("正在读取大目录内部构成，这一步可能需要十几秒…", systemImage: "externaldrive.badge.timemachine")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        case .analyzing:
            Label("所选本机模型正在根据实际子项和体积判断用途与风险…", systemImage: "sparkles")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        case .failed(let detail):
            InlineBanner(
                title: "AI 解读没有完成",
                detail: detail,
                kind: .warning,
                actionTitle: "重试"
            ) {
                Task { await store.analyzeDiskWithLocalAI() }
            }
        case .completed:
            if let analysis = store.diskAIAnalysis {
                Divider()
                Text(analysis.summary)
                    .font(.subheadline.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    StatusPill(text: CNL10n.format("解读 %@ 项", String(describing: analysis.requestedCount)), symbol: "checkmark.circle", style: .success)
                    StatusPill(text: CNL10n.format("深入 %@ 个目录", String(describing: analysis.deepSampledCount)), symbol: "folder.badge.gearshape", style: .neutral)
                    Text(CNL10n.format("覆盖 %@", CleanNestFormatting.bytes(analysis.coveredBytes)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if !analysis.cautions.isEmpty {
                    DisclosureGroup(CNL10n.format("注意事项（%@）", String(describing: analysis.cautions.count)), isExpanded: $cautionsExpanded) {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(analysis.cautions.enumerated()), id: \.offset) { _, caution in
                                Label(caution, systemImage: "exclamationmark.circle")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.top, 7)
                    }
                    .font(.caption.weight(.medium))
                }
                AIFeedbackControl(feedback: store.diskAIFeedback) { helpful in
                    store.recordDiskAIFeedback(helpful: helpful)
                }
            }
        case .idle:
            Text("容量扫描已经完成。点击“AI 深度分析”，即可看到大目录的实际主要构成和安全处理建议。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}

@MainActor
private final class DiskLedgerKeyMonitor: ObservableObject {
    var isEnabled = true
    var onMoveUp: (() -> Void)?
    var onMoveDown: (() -> Void)?
    var onReturn: (() -> Bool)?
    private var monitor: Any?

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isEnabled else { return event }
            let relevantModifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard relevantModifiers.isEmpty else { return event }
            guard let keyWindow = NSApp.keyWindow, event.window === keyWindow else { return event }
            guard keyWindow.attachedSheet == nil, keyWindow.sheetParent == nil, NSApp.modalWindow == nil else {
                return event
            }
            guard !QuickLookPreviewController.isPreviewPanelVisible else { return event }
            if keyWindow.firstResponder is NSTextView { return event }
            if let inputClient = keyWindow.firstResponder as? NSTextInputClient, inputClient.hasMarkedText() {
                return event
            }
            switch event.keyCode {
            case 126: // Up Arrow
                self.onMoveUp?()
                return nil
            case 125: // Down Arrow
                self.onMoveDown?()
                return nil
            case 36, 76: // Return / Enter
                return (self.onReturn?() == true) ? nil : event
            default:
                return event
            }
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}

private struct DiskPerspectiveLedgerPanel: View {
    @EnvironmentObject private var store: AppStore
    let report: DiskReport
    let evidenceReport: DiskEvidenceReport?
    @Binding var perspective: DiskLedgerPerspective
    let focusSearchRequestCount: Int
    let keyboardNavigationEnabled: Bool
    let onScrollToRow: (String) -> Void
    let onFocusPreview: (DiskEntry?) -> Void
    let onQuickLook: (DiskEntry) -> Void
    @StateObject private var keyMonitor = DiskLedgerKeyMonitor()
    @FocusState private var ledgerSearchFocused: Bool
    @FocusState private var largeFileSearchFocused: Bool
    @State private var expandedRowID: String?
    @State private var selectedRowID: String?
    @State private var ledgerSearchText = ""
    @State private var largeFileSearchText = ""
    @State private var largeFileSizeFilter: DiskLargeFileSizeFilter = .all
    @State private var largeFileAgeFilter: DiskLargeFileAgeFilter = .all
    @State private var largeFileSortOrder: DiskLargeFileSortOrder = .largestFirst

    private static func scrollTargetID(for rowID: String) -> String {
        "disk-ledger-row:\(rowID)"
    }

    /// Always resolves the freshest live report so keyboard monitor callbacks never
    /// operate on a stale partial-scan snapshot captured during `.onAppear`.
    private var activeReport: DiskReport {
        store.diskPartialReport ?? store.diskReport ?? report
    }

    private var activeEvidenceReport: DiskEvidenceReport? {
        store.diskEvidenceReport
    }

    private func makeLedger(
        using targetReport: DiskReport? = nil,
        evidence: DiskEvidenceReport? = nil
    ) -> DiskPerspectiveLedger {
        DiskPerspectiveBuilder.make(
            report: targetReport ?? activeReport,
            evidenceReport: evidence ?? activeEvidenceReport,
            perspective: perspective,
            homeDirectory: URL(fileURLWithPath: CleanNestDisplayPath.currentHomePath, isDirectory: true)
        )
    }

    private func filteredLedgerRows(from rows: [DiskLedgerRow]) -> [DiskLedgerRow] {
        let query = ledgerSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return rows }
        return rows.filter { row in
            row.title.localizedCaseInsensitiveContains(query)
                || row.detail.localizedCaseInsensitiveContains(query)
                || row.members.contains { $0.name.localizedCaseInsensitiveContains(query) || $0.url.path.localizedCaseInsensitiveContains(query) }
        }
    }

    private var filteredLargeFiles: [DiskEntry] {
        DiskLargeFileFilter(
            searchText: largeFileSearchText,
            sizeFilter: largeFileSizeFilter,
            ageFilter: largeFileAgeFilter,
            sortOrder: largeFileSortOrder
        ).apply(to: activeReport.largeFiles)
    }

    var body: some View {
        let currentLedger = makeLedger(using: report, evidence: evidenceReport)
        let visibleRows = filteredLedgerRows(from: currentLedger.rows)
        let maxRowBytes = max(visibleRows.map(\.bytes).max() ?? 0, 1)
        let visibleLargeFiles = perspective == .largeFiles ? filteredLargeFiles : []
        return SurfaceCard {
            VStack(alignment: .leading, spacing: 14) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 14) {
                        titleBlock
                        Spacer(minLength: 18)
                        perspectivePicker
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        titleBlock
                        perspectivePicker
                    }
                }

                Text(CNL10n.string(perspectiveDetail))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if perspective == .largeFiles {
                    largeFilesFilterBar(totalCount: report.largeFiles.count, matchedCount: visibleLargeFiles.count)

                    if report.largeFiles.isEmpty {
                        Text("当前扫描范围内尚未记录独立大文件；深入具体目录或执行深度刷新后可查看。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 18)
                    } else if visibleLargeFiles.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "line.3.horizontal.decrease.circle")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                            Text("当前筛选条件下没有匹配的大文件或旧文件")
                                .font(.subheadline.weight(.medium))
                            Button("重置筛选") {
                                largeFileSearchText = ""
                                largeFileSizeFilter = .all
                                largeFileAgeFilter = .all
                                largeFileSortOrder = .largestFirst
                            }
                            .controlSize(.small)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(visibleLargeFiles.enumerated()), id: \.element.id) { index, entry in
                                DiskLargeFileRow(
                                    entry: entry,
                                    isKeyboardSelected: selectedRowID == entry.id,
                                    onSelectRow: { selectedRowID = entry.id },
                                    onFocusPreview: onFocusPreview,
                                    onQuickLook: onQuickLook
                                )
                                .id(Self.scrollTargetID(for: entry.id))
                                if index < visibleLargeFiles.count - 1 {
                                    Divider().padding(.leading, 48)
                                }
                            }
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        ledgerSearchField
                        StatusPill(
                            text: perspective == .directory
                                ? CNL10n.format("本次扫描 %@ 项", String(describing: visibleRows.count))
                                : CNL10n.format("本次扫描 %@ 组", String(describing: visibleRows.count)),
                            symbol: "list.bullet.rectangle",
                            style: .neutral
                        )
                        StatusPill(
                            text: CNL10n.format("已计入 %@", String(describing: CleanNestFormatting.bytes(currentLedger.accountedBytes))),
                            symbol: currentLedger.accountedBytes == currentLedger.reportBytes ? "equal.circle" : "exclamationmark.triangle",
                            style: currentLedger.accountedBytes == currentLedger.reportBytes ? .success : .warning
                        )
                        if currentLedger.containsPartialCoverage {
                            StatusPill(text: "含部分/未知结果", symbol: "exclamationmark.triangle", style: .warning)
                        }
                    }

                    if perspective == .application, currentLedger.unresolvedBytes > 0 {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: "questionmark.circle")
                                .foregroundStyle(CNTheme.warning)
                            Text(CNL10n.format("有 %@ 无法从当前层级确认所属软件。展开“归属待确认”并继续进入目录后，CleanNest 才会按 App 路径重新归类。", CleanNestFormatting.bytes(currentLedger.unresolvedBytes)))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 9)
                        .background(CNTheme.warning.opacity(0.075), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    if currentLedger.rows.isEmpty {
                        Text("这个位置没有可显示的内容，或当前权限不足。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 18)
                    } else if visibleRows.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "line.3.horizontal.decrease.circle")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                            Text("没有符合筛选条件的目录或项目")
                                .font(.subheadline.weight(.medium))
                            Button("清除搜索") {
                                ledgerSearchText = ""
                            }
                            .controlSize(.small)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                    } else {
                        ledgerColumnHeader
                        LazyVStack(spacing: 0) {
                            ForEach(Array(visibleRows.enumerated()), id: \.element.id) { index, row in
                                DiskLedgerListRow(
                                    row: row,
                                    perspective: perspective,
                                    maximumBytes: maxRowBytes,
                                    totalBytes: currentLedger.accountedBytes,
                                    isExpanded: expandedRowID == row.id,
                                    isKeyboardSelected: selectedRowID == row.id,
                                    onSelectRow: { selectedRowID = row.id },
                                    onToggleExpanded: {
                                        staticUpdate {
                                            expandedRowID = expandedRowID == row.id ? nil : row.id
                                        }
                                    },
                                    onFocusPreview: onFocusPreview,
                                    onQuickLook: onQuickLook
                                )
                                .id(Self.scrollTargetID(for: row.id))
                                if index < visibleRows.count - 1 {
                                    Divider().padding(.leading, 48)
                                }
                            }
                        }
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "lock.shield")
                        .foregroundStyle(CNTheme.success)
                    Text("这里改变的只是看法，不是删除权限。占用大不等于可清理；↑↓ 与回车只用于只读浏览，所有视角继续遵守原来的保护边界。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 2)
            }
        }
        .onAppear {
            configureKeyMonitor()
            keyMonitor.isEnabled = keyboardNavigationEnabled
            keyMonitor.start()
        }
        .onChange(of: keyboardNavigationEnabled) { _, newValue in
            keyMonitor.isEnabled = newValue
            configureKeyMonitor()
        }
        .onChange(of: report) { _, _ in
            configureKeyMonitor()
        }
        .onChange(of: evidenceReport) { _, _ in
            configureKeyMonitor()
        }
        .onChange(of: perspective) { _, _ in
            expandedRowID = nil
            selectedRowID = nil
            configureKeyMonitor()
        }
        .onChange(of: report.root) { _, _ in
            expandedRowID = nil
            selectedRowID = nil
            ledgerSearchText = ""
            configureKeyMonitor()
        }
        .onChange(of: ledgerSearchText) { _, _ in
            configureKeyMonitor()
        }
        .onChange(of: largeFileSearchText) { _, _ in
            configureKeyMonitor()
        }
        .onChange(of: largeFileSizeFilter) { _, _ in
            configureKeyMonitor()
        }
        .onChange(of: largeFileAgeFilter) { _, _ in
            configureKeyMonitor()
        }
        .onChange(of: largeFileSortOrder) { _, _ in
            configureKeyMonitor()
        }
        .onChange(of: focusSearchRequestCount) { _, _ in
            if perspective == .largeFiles {
                largeFileSearchFocused = true
            } else {
                ledgerSearchFocused = true
            }
        }
        .onDisappear {
            keyMonitor.stop()
        }
    }

    private func configureKeyMonitor() {
        keyMonitor.onMoveUp = { moveSelection(delta: -1) }
        keyMonitor.onMoveDown = { moveSelection(delta: 1) }
        keyMonitor.onReturn = { activateSelectedRow() }
    }

    private func moveSelection(delta: Int) {
        if perspective == .largeFiles {
            let items = filteredLargeFiles
            guard let targetID = CommandPaletteSelection.moveID(
                currentID: selectedRowID,
                delta: delta,
                in: items.map(\.id)
            ), let target = items.first(where: { $0.id == targetID }) else { return }
            selectedRowID = target.id
            onScrollToRow(Self.scrollTargetID(for: target.id))
            onFocusPreview(target)
        } else {
            let rows = filteredLedgerRows(from: makeLedger().rows)
            guard let targetID = CommandPaletteSelection.moveID(
                currentID: selectedRowID,
                delta: delta,
                in: rows.map(\.id)
            ), let target = rows.first(where: { $0.id == targetID }) else { return }
            selectedRowID = target.id
            onScrollToRow(Self.scrollTargetID(for: target.id))
            if perspective == .directory, let entry = target.members.first, !entry.isDirectory {
                onFocusPreview(entry)
            }
        }
    }

    private func activateSelectedRow() -> Bool {
        guard let selectedRowID else { return false }
        if perspective == .largeFiles {
            guard let entry = filteredLargeFiles.first(where: { $0.id == selectedRowID }) else {
                return false
            }
            onQuickLook(entry)
            return true
        }
        let rows = filteredLedgerRows(from: makeLedger().rows)
        guard let row = rows.first(where: { $0.id == selectedRowID }) else { return false }
        if perspective == .directory, let entry = row.members.first {
            if entry.isDirectory {
                guard !store.diskAIPhase.isBusy && !store.isWorking else { return true }
                Task { await store.analyze(entry.url) }
            } else {
                onQuickLook(entry)
            }
        } else {
            staticUpdate {
                expandedRowID = expandedRowID == row.id ? nil : row.id
            }
        }
        return true
    }

    private var ledgerSearchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("筛选当前层级（⌘F）", text: $ledgerSearchText)
                .textFieldStyle(.plain)
                .font(.caption)
                .focused($ledgerSearchFocused)
            if !ledgerSearchText.isEmpty {
                Button {
                    ledgerSearchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(CNL10n.string("清除搜索"))
            }
        }
        .padding(.horizontal, 9)
        .frame(minWidth: 160, maxWidth: 240, minHeight: 26, maxHeight: 26)
        .background(CNTheme.surface, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(CNTheme.divider, lineWidth: 0.7))
    }

    private func largeFilesFilterBar(totalCount: Int, matchedCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    largeFileSearchField
                    CNSegmentedFilterBar(
                        items: DiskLargeFileSortOrder.allCases,
                        selection: $largeFileSortOrder
                    ) { order in
                        CNL10n.string(order.rawValue)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    largeFileSearchField
                    CNSegmentedFilterBar(
                        items: DiskLargeFileSortOrder.allCases,
                        selection: $largeFileSortOrder
                    ) { order in
                        CNL10n.string(order.rawValue)
                    }
                }
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    sizeFilterMenu
                    ageFilterMenu
                    Spacer(minLength: 6)
                    Text(CNL10n.format("匹配 %d / %d 个文件（只读）", matchedCount, totalCount))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        sizeFilterMenu
                        ageFilterMenu
                    }
                    Text(CNL10n.format("匹配 %d / %d 个文件（只读）", matchedCount, totalCount))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(10)
        .background(CNTheme.surfaceSubtle.opacity(0.45), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(CNTheme.divider.opacity(0.6), lineWidth: 0.7)
        )
    }

    private var largeFileSearchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("搜索大文件名或路径", text: $largeFileSearchText)
                .textFieldStyle(.plain)
                .font(.subheadline)
                .focused($largeFileSearchFocused)
            if !largeFileSearchText.isEmpty {
                Button {
                    largeFileSearchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(CNL10n.string("清除搜索"))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(CNTheme.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(CNTheme.divider, lineWidth: 0.7))
    }

    private var sizeFilterMenu: some View {
        Picker("体积筛选", selection: $largeFileSizeFilter) {
            ForEach(DiskLargeFileSizeFilter.allCases) { option in
                Text(CNL10n.string(option.rawValue)).tag(option)
            }
        }
        .controlSize(.small)
        .frame(maxWidth: 180)
    }

    private var ageFilterMenu: some View {
        Picker("修改时间筛选", selection: $largeFileAgeFilter) {
            ForEach(DiskLargeFileAgeFilter.allCases) { option in
                Text(CNL10n.string(option.rawValue)).tag(option)
            }
        }
        .controlSize(.small)
        .frame(maxWidth: 200)
    }

    private var titleBlock: some View {
        HStack(spacing: 10) {
            CNIconTile(symbol: "list.bullet.rectangle.portrait", tint: CNTheme.accent, size: 31)
            VStack(alignment: .leading, spacing: 2) {
                Text("磁盘占用清单")
                    .font(.system(size: 15.5, weight: .semibold))
                Text(report.root.path)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }

    private var perspectivePicker: some View {
        CNSegmentedFilterBar(
            items: DiskLedgerPerspective.allCases,
            selection: $perspective
        ) { item in
            perspectiveLabel(item)
        }
        .help("同一份扫描结果按目录、所属软件、功能用途或大文件与旧文件重新排列")
    }

    private var ledgerColumnHeader: some View {
        HStack(spacing: 12) {
            Text(perspective == .directory ? "目录 / 证据" : "分组 / 构成")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("占用")
                .frame(width: 112, alignment: .trailing)
            Color.clear.frame(width: 52, height: 1)
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.tertiary)
        .padding(.horizontal, 4)
    }

    private var perspectiveDetail: String {
        switch perspective {
        case .directory:
            return "目录视角保留文件系统原貌；点击箭头进入下一层。数值来自本次扫描，部分结果会单独标明。"
        case .application:
            return "软件视角只合并路径能确认归属的项目；无法确认的内容不会猜测 App 名称。展开分组可查看实际路径。"
        case .function:
            return "功能视角按本机规则区分个人内容、App 数据、本地模型、虚拟机、Agent/开发产物等；这是用途解释，不是清理许可。"
        case .largeFiles:
            return "汇总本次扫描范围内体积最大的文件，支持按大小与静置时长筛选；提供受安全策略保护的快速查看和 Finder 定位，保持只读不删除。"
        }
    }

    private func perspectiveLabel(_ value: DiskLedgerPerspective) -> String {
        switch value {
        case .directory: return CNL10n.string("目录")
        case .application: return CNL10n.string("软件")
        case .function: return CNL10n.string("功能类型")
        case .largeFiles: return CNL10n.string("大文件与旧文件")
        }
    }
}

private struct DiskLargeFileRow: View {
    @EnvironmentObject private var store: AppStore
    let entry: DiskEntry
    var isKeyboardSelected: Bool = false
    var onSelectRow: () -> Void = {}
    let onFocusPreview: (DiskEntry?) -> Void
    let onQuickLook: (DiskEntry) -> Void
    @State private var canQuickLook = false

    private var stalenessBand: TreemapStalenessBand {
        TreemapStalenessBand.classify(modifiedAt: entry.modifiedAt)
    }

    private var stalenessStyle: StatusPill.Style {
        switch stalenessBand {
        case .activeRecent, .moderate: return .neutral
        case .stale, .dormant: return .warning
        case .unknown: return .neutral
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if canQuickLook, FilePreviewSafetyPolicy.supportsRichThumbnail(for: entry.url) {
                Button {
                    onQuickLook(entry)
                } label: {
                    LazyFileThumbnailView(
                        url: entry.url,
                        fallbackSymbol: "doc.fill",
                        tint: CNTheme.accent,
                        size: 34,
                        cornerRadius: 8
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(CNL10n.format("快速查看 %@", entry.name))
                .help(CNL10n.string("快速查看（空格）"))
            } else {
                CNIconTile(symbol: "doc.fill", tint: CNTheme.accent, size: 34)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if let modifiedAt = entry.modifiedAt {
                        StatusPill(
                            text: CNL10n.age(CleanNestFormatting.age(from: modifiedAt)),
                            symbol: "clock",
                            style: stalenessStyle
                        )
                    }
                }
                Text(CleanNestDisplayPath.abbreviatingCurrentHome(entry.url.deletingLastPathComponent().path))
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(CleanNestFormatting.bytes(entry.bytes))
                .font(.subheadline.weight(.semibold))
                .monospacedMetric()
                .frame(width: 92, alignment: .trailing)

            Group {
                if canQuickLook {
                    Button {
                        onQuickLook(entry)
                    } label: {
                        Image(systemName: "eye")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(CNL10n.format("快速查看 %@", entry.name))
                    .help(CNL10n.string("快速查看（空格）"))
                } else {
                    Color.clear
                        .accessibilityHidden(true)
                }
            }
            .frame(width: 24, height: 22, alignment: .center)

            Button {
                store.revealInFinder(entry.url)
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.borderless)
            .frame(width: 24, height: 22, alignment: .center)
            .accessibilityLabel(CNL10n.format("在 Finder 中查看 %@", entry.name))
            .help("在 Finder 中显示")
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .background(
            isKeyboardSelected ? CNTheme.accent.opacity(0.09) : Color.clear,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            onSelectRow()
        }
        .onHover { hovering in
            if hovering, canQuickLook {
                onFocusPreview(entry)
            }
        }
        .task(id: entry.url) {
            let url = entry.url
            canQuickLook = await Task.detached(priority: .utility) {
                FilePreviewSafetyPolicy.evaluate(url: url).allowedURL != nil
            }.value
        }
        .contextMenu {
            if canQuickLook {
                Button("快速查看") { onQuickLook(entry) }
            }
            Button("在 Finder 中显示") { store.revealInFinder(entry.url) }
        }
    }
}

private struct DiskLedgerListRow: View {
    @EnvironmentObject private var store: AppStore
    let row: DiskLedgerRow
    let perspective: DiskLedgerPerspective
    let maximumBytes: Int64
    let totalBytes: Int64
    let isExpanded: Bool
    var isKeyboardSelected: Bool = false
    var onSelectRow: () -> Void = {}
    let onToggleExpanded: () -> Void
    let onFocusPreview: (DiskEntry?) -> Void
    let onQuickLook: (DiskEntry) -> Void

    private var fraction: Double {
        guard maximumBytes > 0 else { return 0 }
        return max(0.012, min(1, Double(row.bytes) / Double(maximumBytes)))
    }

    @State private var resolvedBundle: (id: String, url: URL)?

    var body: some View {
        let identifier = perspective == .application ? row.ownerIdentifier : nil
        let appURL = resolvedBundle?.id == identifier ? resolvedBundle?.url : nil
        let titleText = appURL?.deletingPathExtension().lastPathComponent ?? row.title
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                ledgerIcon(appURL: appURL)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Text(titleText)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        if row.members.count > 1 {
                            Text(CNL10n.format("%d 项", row.members.count))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(row.detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: 7) {
                        evidenceBadge
                        coverageBadge
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .trailing, spacing: 4) {
                    Text(CleanNestFormatting.bytes(row.bytes))
                        .font(.subheadline.weight(.semibold))
                        .monospacedMetric()
                    Text(CNL10n.format("占本次扫描 %d%%", Int((Double(row.bytes) / Double(max(1, totalBytes)) * 100).rounded())))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .frame(width: 112, alignment: .trailing)

                HStack(spacing: 4) {
                    actionButton
                    Menu {
                        rowActionMenuContent
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel(CNL10n.string("更多操作"))
                    .help("更多操作（与右键菜单同源）")
                }
                .frame(width: 78, alignment: .trailing)
            }
            .padding(.vertical, 11)

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.10))
                    Capsule()
                        .fill(barTint.opacity(0.78))
                        .frame(width: proxy.size.width * fraction)
                }
            }
            .frame(height: 4)
            .padding(.leading, 48)
            .padding(.bottom, 9)

            if isExpanded, perspective != .directory {
                memberLedger
            }
        }
        .padding(.horizontal, 6)
        .background(
            isKeyboardSelected ? CNTheme.accent.opacity(0.09) : Color.clear,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            onSelectRow()
        }
        .onHover { hovering in
            guard hovering,
                  perspective == .directory,
                  let entry = row.members.first,
                  !entry.isDirectory else { return }
            onFocusPreview(entry)
        }
        .contextMenu {
            rowActionMenuContent
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(CNL10n.format("%@，占用 %@，%@，%@", titleText, CleanNestFormatting.bytes(row.bytes), evidenceText, coverageText))
        .task(id: identifier) {
            guard let identifier, identifier.contains(".") else { resolvedBundle = nil; return }
            let url = await ApplicationIconCache.shared.applicationURL(forBundleIdentifier: identifier)
            if !Task.isCancelled { resolvedBundle = url.map { (identifier, $0) } }
        }
    }

    @ViewBuilder
    private var rowActionMenuContent: some View {
        let isAggregated = row.members.count > 1 && perspective != .directory
        if perspective != .directory {
            Button(isExpanded ? "收起构成" : "展开构成", action: onToggleExpanded)
        }
        if let first = row.members.first {
            if !first.isDirectory {
                Button(isAggregated ? "快速查看第一项" : "快速查看") { onQuickLook(first) }
            }
            Button(isAggregated ? "在 Finder 中查看第一项（不批量操作整组）" : "在 Finder 中显示") {
                store.revealInFinder(first.url)
            }
        }
    }

    @ViewBuilder
    private func ledgerIcon(appURL: URL?) -> some View {
        if let url = appURL {
            BundleIcon(path: url.path)
                .scaledToFit()
                .frame(width: 32, height: 32)
                .padding(3)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        } else if perspective == .directory,
                  let entry = row.members.first,
                  !entry.isDirectory,
                  FilePreviewSafetyPolicy.supportsRichThumbnail(for: entry.url) {
            Button {
                onQuickLook(entry)
            } label: {
                LazyFileThumbnailView(
                    url: entry.url,
                    fallbackSymbol: symbol,
                    tint: barTint,
                    size: 38,
                    cornerRadius: 9
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(CNL10n.format("快速查看 %@", entry.name))
            .help(CNL10n.string("快速查看（空格）"))
        } else {
            CNIconTile(symbol: symbol, tint: barTint, size: 38)
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        if perspective == .directory, let entry = row.members.first {
            if entry.isDirectory {
                Button {
                    Task { await store.analyze(entry.url) }
                } label: {
                    Image(systemName: "chevron.right")
                }
                .buttonStyle(.borderless)
                .disabled(store.diskAIPhase.isBusy || store.isWorking)
                .accessibilityLabel(CNL10n.string("进入并分析"))
                .help("进入并分析")
            } else {
                HStack(spacing: 8) {
                    Button {
                        onQuickLook(entry)
                    } label: {
                        Image(systemName: "eye")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(CNL10n.string("快速查看"))
                    .help(CNL10n.string("快速查看（空格）"))

                    Button {
                        store.revealInFinder(entry.url)
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(CNL10n.string("在 Finder 中显示"))
                    .help("在 Finder 中显示")
                }
            }
        } else {
            Button(action: onToggleExpanded) {
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(CNL10n.string(isExpanded ? "收起实际构成" : "展开实际构成"))
            .help(isExpanded ? "收起实际构成" : "展开实际构成")
        }
    }

    private var memberLedger: some View {
        VStack(spacing: 0) {
            ForEach(Array(row.members.enumerated()), id: \.element.id) { index, member in
                HStack(spacing: 10) {
                    if !member.isDirectory, FilePreviewSafetyPolicy.supportsRichThumbnail(for: member.url) {
                        Button {
                            onQuickLook(member)
                        } label: {
                            LazyFileThumbnailView(
                                url: member.url,
                                fallbackSymbol: "doc",
                                tint: CNTheme.accent,
                                size: 22,
                                cornerRadius: 5
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(CNL10n.format("快速查看 %@", member.name))
                        .help(CNL10n.string("快速查看（空格）"))
                    } else {
                        Image(systemName: member.isDirectory ? "folder" : "doc")
                            .foregroundStyle(.secondary)
                            .frame(width: 20)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(member.name)
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                        Text(member.url.path)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 12)
                    Text(CleanNestFormatting.bytes(member.bytes))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if !member.isDirectory {
                        Button {
                            onQuickLook(member)
                        } label: {
                            Image(systemName: "eye")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(CNL10n.string("快速查看"))
                        .help(CNL10n.string("快速查看（空格）"))
                    }
                    Button {
                        store.revealInFinder(member.url)
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(CNL10n.string("在 Finder 中显示"))
                    .help("在 Finder 中显示")
                    if member.isDirectory {
                        Button {
                            Task { await store.analyze(member.url) }
                        } label: {
                            Image(systemName: "arrow.right.circle")
                        }
                        .buttonStyle(.borderless)
                        .disabled(store.diskAIPhase.isBusy || store.isWorking)
                        .accessibilityLabel(CNL10n.string("把此目录作为新的扫描范围"))
                        .help("把此目录作为新的扫描范围")
                    }
                }
                .padding(.vertical, 8)
                .onHover { hovering in
                    if hovering, !member.isDirectory {
                        onFocusPreview(member)
                    }
                }
                if index < row.members.count - 1 { Divider().padding(.leading, 30) }
            }
        }
        .padding(.leading, 48)
        .padding(.trailing, 24)
        .padding(.bottom, 10)
        .background(Color.secondary.opacity(0.035), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private var evidenceBadge: some View {
        Label(evidenceText, systemImage: evidenceSymbol)
            .font(.caption2.weight(.medium))
            .foregroundStyle(evidenceTint)
    }

    private var coverageBadge: some View {
        Label(coverageText, systemImage: coverageSymbol)
            .font(.caption2.weight(.medium))
            .foregroundStyle(coverageTint)
    }

    private var evidenceText: String {
        switch row.classificationEvidence {
        case .directPath: return perspective == .directory ? "目录实测" : "路径归属规则"
        case .localRule: return "本机规则归类"
        case .unresolved: return "归属待确认"
        }
    }

    private var evidenceSymbol: String {
        switch row.classificationEvidence {
        case .directPath: return "checkmark.seal"
        case .localRule: return "line.3.horizontal.decrease.circle"
        case .unresolved: return "questionmark.circle"
        }
    }

    private var evidenceTint: Color {
        row.classificationEvidence == .unresolved ? CNTheme.warning : CNTheme.accent
    }

    private var coverageText: String {
        switch row.coverage {
        case .complete: return "目录遍历完成"
        case .partial: return "目录容量为部分结果"
        case .unknown: return "完整度未知"
        }
    }

    private var coverageSymbol: String {
        switch row.coverage {
        case .complete: return "checkmark.circle"
        case .partial: return "exclamationmark.triangle"
        case .unknown: return "questionmark.circle"
        }
    }

    private var coverageTint: Color {
        row.coverage == .complete ? CNTheme.success : CNTheme.warning
    }

    private var barTint: Color {
        guard let group = row.functionalGroup else {
            return row.classificationEvidence == .unresolved ? CNTheme.warning : CNTheme.accent
        }
        switch group {
        case .personalContent: return CNTheme.mint
        case .applicationsAndData: return CNTheme.accent
        case .localAIModels: return CNTheme.mint
        case .virtualMachinesAndContainers: return CNTheme.cyan
        case .developmentAndAgents: return Color.orange
        case .downloadsAndInstallers: return CNTheme.warning
        case .cachesAndTemporary: return Color.teal
        case .cloudAndSync: return Color.blue
        case .logsAndDiagnostics: return Color.gray
        case .systemAndShared: return Color.teal
        case .unknown: return CNTheme.warning
        }
    }

    private var symbol: String {
        if perspective == .directory {
            return row.members.first?.isDirectory == true ? "folder.fill" : "doc.fill"
        }
        if perspective == .application { return "app.fill" }
        switch row.functionalGroup {
        case .personalContent: return "person.crop.rectangle.stack"
        case .applicationsAndData: return "app.dashed"
        case .localAIModels: return "cpu"
        case .virtualMachinesAndContainers: return "shippingbox.fill"
        case .developmentAndAgents: return "hammer.fill"
        case .downloadsAndInstallers: return "arrow.down.app.fill"
        case .cachesAndTemporary: return "clock.arrow.circlepath"
        case .cloudAndSync: return "icloud.fill"
        case .logsAndDiagnostics: return "doc.text.magnifyingglass"
        case .systemAndShared: return "gearshape.2.fill"
        case .unknown, nil: return "questionmark.folder.fill"
        }
    }
}

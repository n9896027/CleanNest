import SwiftUI
import CleanNestCore

struct CleanupView: View {
    @EnvironmentObject private var store: AppStore
    @FocusState private var searchFieldFocused: Bool
    @State private var searchText = ""
    @State private var frozenDetail = ""
    @State private var frozenCount = 0
    @State private var confirmingTrash = false
    @State private var confirmingMountedInstallerEject = false
    @State private var mountedInstallerPendingEject: MountedInstallerVolume?
    @State private var showingScanDiagnostics = false
    @State private var showingExecutionLedger = false
    @State private var detailCandidate: CleanupCandidate?
    @State private var focusedPreviewCandidate: CleanupCandidate?
    @State private var previewOwnerID = UUID()

    private var isFilteringCandidates: Bool {
        store.cleanupFilterColdCachesOnly
            || !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var dormantColdCacheCount: Int {
        store.cleanupCandidates.filter {
            $0.kind == .projectArtifact && $0.projectArtifactEvidence?.activityTier == .dormant
        }.count
    }

    private var hasProjectArtifactCandidates: Bool {
        store.cleanupCandidates.contains { $0.kind == .projectArtifact }
    }

    private var scanOptionsChangedSinceLastScan: Bool {
        guard store.cleanupHasScanned else { return false }
        return store.includeMediaAndDuplicates != store.cleanupScanIncludedMediaAndDuplicates
            || store.includeApplicationCaches != store.cleanupScanIncludedApplicationCaches
            || store.optedInWorkspaceRoots != store.cleanupScanWorkspaceRoots
            || store.projectArtifactMinimumInactiveDays != store.cleanupScanProjectArtifactInactiveDays
    }

    private var activeRestorableItemCount: Int {
        store.cleanupExecutionLedger.records.reduce(0) { $0 + (store.ledgerPresence[$1.id]?.restorable.count ?? 0) }
    }

    private var hasActiveExecutionLedgerAttention: Bool {
        activeRestorableItemCount > 0
            || store.cleanupExecutionLedgerDiagnostic != nil
            || store.cleanupExecutionLedger.records.contains { !$0.isComplete }
    }

    private var executionLedgerSummary: String {
        let count = store.cleanupExecutionLedger.records.count
        if activeRestorableItemCount > 0 {
            return CNL10n.format("%d 项仍在废纸篓可恢复 · 共 %d 次记录", activeRestorableItemCount, count)
        }
        if store.cleanupExecutionLedgerDiagnostic != nil {
            return CNL10n.string("账本需要复核")
        }
        return CNL10n.format("%d 次历史记录 · 废纸篓项目均已清空或已恢复", count)
    }

    private var filteredCandidates: [CleanupCandidate] {
        let base: [CleanupCandidate]
        if store.cleanupFilterColdCachesOnly {
            base = store.cleanupCandidates.filter {
                $0.kind == .projectArtifact && $0.projectArtifactEvidence?.activityTier == .dormant
            }
        } else {
            base = store.cleanupCandidates
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return base }
        return base.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.url.path.localizedCaseInsensitiveContains(query)
                || $0.kind.displayName.localizedCaseInsensitiveContains(query)
                || $0.kind.rawValue.localizedCaseInsensitiveContains(query)
        }
    }

    private func makeGroupedCandidates() -> [(CleanupKind, [CleanupCandidate])] {
        let filtered = filteredCandidates
        guard !filtered.isEmpty else { return [] }
        let grouped = Dictionary(grouping: filtered, by: \.kind)
        var originalOrder: [String: Int] = [:]
        originalOrder.reserveCapacity(filtered.count)
        for (index, item) in filtered.enumerated() where originalOrder[item.id] == nil {
            originalOrder[item.id] = index
        }

        return CleanupKind.allCases.compactMap { kind -> (CleanupKind, [CleanupCandidate])? in
            guard let items = grouped[kind], !items.isEmpty else { return nil }
            let ranked = items.map { item in
                (
                    candidate: item,
                    learningRank: store.cleanupLearningRank(for: item),
                    aiPriority: store.aiAdvice(for: item)?.priority ?? 4,
                    originalIndex: originalOrder[item.id, default: .max]
                )
            }
            let sorted = ranked.sorted { lhs, rhs in
                if lhs.learningRank != rhs.learningRank {
                    return lhs.learningRank < rhs.learningRank
                }
                if lhs.aiPriority != rhs.aiPriority {
                    return lhs.aiPriority < rhs.aiPriority
                }
                return lhs.originalIndex < rhs.originalIndex
            }.map(\.candidate)
            return (kind, sorted)
        }
    }

    private var pageSubtitle: String {
        guard store.cleanupHasScanned, !store.cleanupCandidates.isEmpty else {
            return CNL10n.string("先选择要处理的项目；所有操作都会先移到废纸篓。")
        }
        let bytes = store.cleanupCandidates.reduce(Int64(0)) { $0 + $1.allocatedBytes }
        return CNL10n.format(
            "找到 %d 个可处理候选 · %@；未经选择不会处理。",
            store.cleanupCandidates.count,
            CleanNestFormatting.bytes(bytes)
        )
    }

    private var scanDiagnosticsSummary: String {
        guard let session = store.cleanupScanSession else { return "" }
        return CNL10n.format(
            "%@ 项候选 · %@/%@ 个位置可读 · %d 条未纳入路径",
            String(describing: session.candidateCount),
            String(describing: session.checkedRootCount),
            String(describing: session.roots.count),
            session.issues.count
        )
    }

    private var scanCoverageWarning: (title: String, detail: String)? {
        guard let session = store.cleanupScanSession else { return nil }
        let blockedRoots = session.roots.filter { $0.status == .unreadable || $0.status == .unsafe }
        let limitingSkips = session.skips.filter {
            switch $0.reason {
            case .unreadable, .unsafeRoot, .depthLimit, .fileLimit, .hashLimit:
                return true
            case .cloudPlaceholder, .symbolicLink, .packageBoundary:
                return false
            }
        }
        guard !blockedRoots.isEmpty || !limitingSkips.isEmpty else { return nil }

        var parts: [String] = []
        if !blockedRoots.isEmpty {
            parts.append(CNL10n.format("%@ 个位置未能安全读取", String(describing: blockedRoots.count)))
        }
        if !limitingSkips.isEmpty {
            let skippedCount = limitingSkips.reduce(0) { $0 + $1.count }
            parts.append(CNL10n.format("%@ 项因读取或本轮上限未纳入", String(describing: skippedCount)))
        }
        return (
            CNL10n.string("本次扫描不完整"),
            CNL10n.format("%@。未扫描内容不会成为候选，也不会被处理。", parts.joined(separator: "；"))
        )
    }

    var body: some View {
        let groups = store.cleanupHasScanned && !store.cleanupCandidates.isEmpty ? makeGroupedCandidates() : []
        return VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        PageHeader(
                            title: "清理空间",
                            subtitle: pageSubtitle
                        ) {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 8) {
                                    Button("选中建议项") {
                                        store.selectedCleanupIDs = Set(store.cleanupCandidates.filter {
                                            $0.isRecommended && $0.isSelectableInCleanupUI
                                        }.map(\.id))
                                    }
                                    .cnGlassButton()
                                    .disabled(store.cleanupCandidates.isEmpty)
                                    if store.cleanupScanIsActive {
                                        Button("取消", role: .cancel) {
                                            store.cancelCleanupScan()
                                        }
                                        .cnGlassButton(prominent: true)
                                    } else {
                                        CNCeramicActionButton(
                                            title: store.cleanupHasScanned ? "重新扫描" : "开始扫描",
                                            symbol: "arrow.clockwise",
                                            disabled: store.isWorking
                                        ) {
                                            Task { await store.scanCleanup() }
                                        }
                                    }
                                }
                                // Narrow window retains a single primary action to prevent button wrapping clutter.
                                Group {
                                    if store.cleanupScanIsActive {
                                        Button("取消", role: .cancel) {
                                            store.cancelCleanupScan()
                                        }
                                        .cnGlassButton(prominent: true)
                                    } else {
                                        CNCeramicActionButton(
                                            title: store.cleanupHasScanned ? "重新扫描" : "开始扫描",
                                            symbol: "arrow.clockwise",
                                            disabled: store.isWorking
                                        ) {
                                            Task { await store.scanCleanup() }
                                        }
                                    }
                                }
                            }
                        }

                        CleanupProgressStrip()
                        CleanupResultLine()
                        if let warning = scanCoverageWarning {
                            InlineBanner(
                                title: warning.title,
                                detail: warning.detail,
                                kind: .warning,
                                actionTitle: "查看扫描诊断",
                                action: {
                                    showingScanDiagnostics = true
                                    staticUpdate {
                                        proxy.scrollTo("cleanup-scan-diagnostics", anchor: .top)
                                    }
                                }
                            )
                        }

                        if store.cleanupHasScanned, !store.mountedInstallerVolumes.isEmpty {
                            MountedInstallerVolumesCard(
                                volumes: store.mountedInstallerVolumes,
                                ejectingID: store.ejectingMountedInstallerID
                            ) { volume in
                                mountedInstallerPendingEject = volume
                                confirmingMountedInstallerEject = true
                            }
                        }

                        if let mountedInstallerMessage = store.mountedInstallerMessage {
                            InlineBanner(
                                title: store.mountedInstallerMessageIsWarning
                                    ? "安装介质需要处理"
                                    : "安装介质已更新",
                                detail: mountedInstallerMessage,
                                kind: store.mountedInstallerMessageIsWarning ? .warning : .success
                            )
                        }

                        if let skippedMessage = store.cleanupPreflightSkippedMessage {
                            InlineBanner(
                                title: "这个项目刚刚有了新活动，已跳过",
                                detail: skippedMessage,
                                kind: .warning,
                                actionTitle: "重新扫描"
                            ) {
                                Task { await store.scanCleanup() }
                            }
                        }

                        if !store.cleanupReviewItems.isEmpty {
                            CleanupReviewCard(items: store.cleanupReviewItems)
                        }

                        if hasActiveExecutionLedgerAttention {
                            CNDetailSection(
                                title: "最近清理与恢复",
                                summary: executionLedgerSummary,
                                symbol: "arrow.uturn.backward.circle",
                                isExpanded: $showingExecutionLedger
                            ) {
                                CleanupExecutionLedgerCard(
                                    snapshot: store.cleanupExecutionLedger,
                                    diagnostic: store.cleanupExecutionLedgerDiagnostic,
                                    initiallyExpandedRecordID: store.requestedCleanupLedgerRecordID
                                )
                            }
                            .id("cleanup-execution-ledger")
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                cleanupSearchField
                                if isFilteringCandidates {
                                    Button("清空筛选") {
                                        searchText = ""
                                        store.cleanupFilterColdCachesOnly = false
                                    }
                                    .cnGlassButton()
                                    .controlSize(.small)
                                    .help(CNL10n.string("只重置筛选条件，保留已勾选项目"))
                                }
                                if store.selectedCleanupCount > 0 {
                                    Button("清空选择") {
                                        store.clearCleanupSelection()
                                    }
                                    .controlSize(.small)
                                    .help(CNL10n.string("只清空当前勾选，保留筛选条件"))
                                }
                            }
                            if hasProjectArtifactCandidates || store.cleanupFilterColdCachesOnly {
                                CNSegmentedFilterBar(
                                    items: [
                                        CNSegmentedFilterItem(
                                            id: false,
                                            title: CNL10n.string("全部候选"),
                                            badgeCount: store.cleanupCandidates.count
                                        ),
                                        CNSegmentedFilterItem(
                                            id: true,
                                            title: CNL10n.string("可重建冷缓存"),
                                            badgeCount: dormantColdCacheCount
                                        )
                                    ],
                                    selection: $store.cleanupFilterColdCachesOnly
                                )
                            }
                            scanOptions
                            if scanOptionsChangedSinceLastScan {
                                InlineBanner(
                                    title: "扫描选项已更改",
                                    detail: "当前列表仍是上次扫描结果；点击“重新扫描”以按新范围更新候选。",
                                    kind: .info,
                                    actionTitle: "重新扫描"
                                ) {
                                    Task { await store.scanCleanup() }
                                }
                            }
                        }

                        if !store.cleanupHasScanned {
                            EmptyPanel(
                                symbol: "sparkle.magnifyingglass",
                                title: "先扫描，再做决定",
                                detail: "CleanNest 会检查缓存、桌面/下载安装包、已挂载安装介质和大型媒体；启用媒体分析时还会用本机 SHA-256 查找字节完全相同的副本。扫描不会改动文件。",
                                actionTitle: "扫描可清理内容"
                            ) {
                                Task { await store.scanCleanup() }
                            }
                        } else if store.cleanupCandidates.isEmpty {
                            EmptyPanel(
                                symbol: "checkmark.seal",
                                title: "这里很干净",
                                detail: "本次没有发现建议清理的内容。你可以稍后重新扫描。",
                                actionTitle: "重新扫描"
                            ) {
                                Task { await store.scanCleanup() }
                            }
                        } else if groups.isEmpty {
                            EmptyPanel(
                                symbol: "line.3.horizontal.decrease.circle",
                                title: "没有符合筛选条件的项目",
                                detail: "清除筛选条件即可查看完整结果。",
                                actionTitle: "显示全部候选"
                            ) {
                                searchText = ""
                                store.cleanupFilterColdCachesOnly = false
                            }
                        } else {
                            ViewThatFits(in: .horizontal) {
                                HStack(alignment: .top, spacing: 14) {
                                    VStack(spacing: 12) {
                                        ForEach(groups, id: \.0) { kind, items in
                                            CleanupGroup(
                                                kind: kind,
                                                candidates: items,
                                                isFiltering: isFilteringCandidates,
                                                initialExpandedOverride: store.snapshotFocusedCleanupKind.map { $0 == kind },
                                                onShowCandidateDetails: { detailCandidate = $0 },
                                                onFocusCandidate: { focusedPreviewCandidate = $0 },
                                                onQuickLookCandidate: { candidate in
                                                    focusedPreviewCandidate = candidate
                                                    QuickLookPreviewController.shared.togglePreview(
                                                        url: candidate.url,
                                                        title: candidate.name,
                                                        ownerID: previewOwnerID
                                                    )
                                                },
                                                onQuickLookURL: { url, title in
                                                    QuickLookPreviewController.shared.togglePreview(
                                                        url: url,
                                                        title: title,
                                                        ownerID: previewOwnerID
                                                    )
                                                }
                                            )
                                            .id("cleanup-group-\(kind.rawValue)")
                                        }
                                    }
                                    .frame(minWidth: 520, maxWidth: .infinity)

                                    cleanupInspectorSidebar
                                        .frame(width: 280)
                                }

                                VStack(spacing: 12) {
                                    ForEach(groups, id: \.0) { kind, items in
                                        CleanupGroup(
                                            kind: kind,
                                            candidates: items,
                                            isFiltering: isFilteringCandidates,
                                            initialExpandedOverride: store.snapshotFocusedCleanupKind.map { $0 == kind },
                                            onShowCandidateDetails: { detailCandidate = $0 },
                                            onFocusCandidate: { focusedPreviewCandidate = $0 },
                                            onQuickLookCandidate: { candidate in
                                                focusedPreviewCandidate = candidate
                                                QuickLookPreviewController.shared.togglePreview(
                                                    url: candidate.url,
                                                    title: candidate.name,
                                                    ownerID: previewOwnerID
                                                )
                                            },
                                            onQuickLookURL: { url, title in
                                                QuickLookPreviewController.shared.togglePreview(
                                                    url: url,
                                                    title: title,
                                                    ownerID: previewOwnerID
                                                )
                                            }
                                        )
                                        .id("cleanup-group-\(kind.rawValue)")
                                    }
                                }
                            }
                        }

                        if !store.cleanupCandidates.isEmpty {
                            LocalAIAdviceCard()
                        }

                        if !hasActiveExecutionLedgerAttention,
                           !store.cleanupExecutionLedger.records.isEmpty {
                            CNDetailSection(
                                title: "历史清理账本与恢复",
                                summary: executionLedgerSummary,
                                symbol: "list.bullet.clipboard",
                                isExpanded: $showingExecutionLedger
                            ) {
                                CleanupExecutionLedgerCard(
                                    snapshot: store.cleanupExecutionLedger,
                                    diagnostic: store.cleanupExecutionLedgerDiagnostic,
                                    initiallyExpandedRecordID: store.requestedCleanupLedgerRecordID
                                )
                            }
                            .id("cleanup-execution-ledger")
                        }

                        if let session = store.cleanupScanSession {
                            CNDetailSection(
                                title: "扫描诊断",
                                summary: scanDiagnosticsSummary,
                                symbol: "doc.text.magnifyingglass",
                                isExpanded: $showingScanDiagnostics
                            ) {
                                VStack(alignment: .leading, spacing: 18) {
                                    if !session.issues.isEmpty {
                                        CleanupScanIssuesCard(issues: session.issues)
                                    }
                                    CleanupScanSessionCard(
                                        session: session,
                                        mediaScanEnabled: store.cleanupScanIncludedMediaAndDuplicates
                                    )
                                }
                            }
                            .id("cleanup-scan-diagnostics")
                        }
                    }
                    .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
                    .padding(CNTheme.pagePadding)
                    .padding(.bottom, store.cleanupCandidates.isEmpty ? 0 : 112)
                }
                .onAppear {
                    store.refreshCleanupExecutionLedgerPresence()
                    if let target = store.requestedSnapshotScrollTarget {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            proxy.scrollTo(target, anchor: .top)
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            proxy.scrollTo(target, anchor: .top)
                        }
                    }
                    if let requested = store.requestedCleanupLedgerRecordID {
                        showingExecutionLedger = true
                        staticUpdate {
                            proxy.scrollTo("cleanup-execution-ledger", anchor: .top)
                        }
                        DispatchQueue.main.async {
                            if store.requestedCleanupLedgerRecordID == requested {
                                store.requestedCleanupLedgerRecordID = nil
                            }
                        }
                    }
                }
                .onChange(of: store.requestedCleanupLedgerRecordID) { _, requested in
                    guard let requested else { return }
                    store.refreshCleanupExecutionLedgerPresence()
                    showingExecutionLedger = true
                    staticUpdate {
                        proxy.scrollTo("cleanup-execution-ledger", anchor: .top)
                    }
                    DispatchQueue.main.async {
                        if store.requestedCleanupLedgerRecordID == requested {
                            store.requestedCleanupLedgerRecordID = nil
                        }
                    }
                }
            }

            if !store.cleanupCandidates.isEmpty {
                let basket = store.cleanupBasketSummary
                CleanupProcessingBasketBar(
                    summary: basket,
                    disabled: basket.selectedCount == 0 || store.isWorking,
                    onClear: { store.clearCleanupSelection() },
                    onReview: {
                        if let plan = store.prepareCleanupConfirmationPlan() {
                            frozenCount = plan.targets.count
                            frozenDetail = confirmationDetail
                            if let expiry = plan.expiresAt {
                                frozenDetail += "\n" + CNL10n.format("确认有效至 %@", expiry.formatted(date: .omitted, time: .standard))
                            }
                            confirmingTrash = true
                        }
                    }
                )
                .motionMark(.confirm, value: store.selectedCleanupIDs)
            }
        }
        .alert(CNL10n.format("将 %@ 项移到废纸篓？", String(frozenCount)), isPresented: $confirmingTrash) {
            Button("返回检查", role: .cancel) {
                store.cancelCleanupConfirmationPlan()
            }
            Button("移到废纸篓") {
                Task { await store.trashSelectedCleanup() }
            }
        } message: {
            Text(frozenDetail)
        }
        .confirmationDialog(
            mountedInstallerPendingEject.map {
                CNL10n.format("推出“%@”？", $0.displayName)
            } ?? CNL10n.string("推出安装介质？"),
            isPresented: $confirmingMountedInstallerEject,
            titleVisibility: .visible,
            presenting: mountedInstallerPendingEject
        ) { volume in
            Button("安全推出") {
                Task { await store.ejectMountedInstaller(volume) }
            }
            Button("取消", role: .cancel) { }
        } message: { volume in
            if volume.sourceExists {
                Text("只会卸载当前磁盘映像，不会删除或移动原始安装包。请先关闭从该卷打开的安装程序。")
            } else {
                Text("原始安装包路径已不存在。推出后桌面图标会消失；若要再次打开，需要重新下载安装包。")
            }
        }
        .sheet(item: $detailCandidate) { candidate in
            CleanupCandidateDetailView(candidate: candidate)
        }
        .background {
            Button("聚焦搜索") {
                searchFieldFocused = true
            }
            .keyboardShortcut("f", modifiers: .command)
            .frame(width: 0, height: 0)
            .opacity(0.001)
            .accessibilityHidden(true)
        }
        .quickLookSpaceHandler(
            url: focusedPreviewCandidate?.url,
            title: focusedPreviewCandidate?.name,
            isEnabled: detailCandidate == nil
        )
        .onDisappear {
            QuickLookPreviewController.shared.dismiss(ownerID: previewOwnerID)
        }
    }

    private var cleanupInspectorSidebar: some View {
        let inspected = focusedPreviewCandidate
            ?? store.cleanupCandidates.first(where: { store.selectedCleanupIDs.contains($0.id) })
            ?? store.cleanupCandidates.first
        return SurfaceCard(
            title: "选择依据与恢复说明",
            symbol: "sidebar.right",
            prominence: .quiet,
            tint: CNTheme.accent
        ) {
            if let candidate = inspected {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(candidate.name)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(2)
                        Text(CleanNestFormatting.bytes(candidate.allocatedBytes))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(CNTheme.accent)
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 5) {
                        Text("选中依据")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                        Text(CNL10n.string(candidate.detail))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text("保护与边界")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                        Text(candidate.isSelectableInCleanupUI
                             ? CNL10n.string("可勾选处理；当前未受活跃保护限制。")
                             : CNL10n.string("当前处于安全保护状态，需人工核对或保持保留。"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(candidate.isSelectableInCleanupUI ? .secondary : CNTheme.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text("恢复路径")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                        Text("移入废纸篓前会写入本机操作账本；清空废纸篓前可在「记录与恢复」中按身份放回原位。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if !store.cleanupProtectedHotArtifacts.isEmpty {
                        Divider()
                        Text(CNL10n.format("已自动保护 %d 个近期活跃项目构建目录，不加入勾选。", store.cleanupProtectedHotArtifacts.count))
                            .font(.system(size: 11))
                            .foregroundStyle(CNTheme.success)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button("查看完整详情") {
                        detailCandidate = candidate
                    }
                    .cnGlassButton()
                    .controlSize(.small)
                }
            } else {
                Text("点击任意候选项即可查看选中依据、保护原因与废纸篓恢复路径。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var cleanupSearchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索名称或路径", text: $searchText)
                .textFieldStyle(.plain)
                .focused($searchFieldFocused)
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
        .padding(.horizontal, 11)
        .frame(minWidth: 220, maxWidth: .infinity, minHeight: 34, maxHeight: 34)
        .background(CNTheme.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(CNTheme.divider, lineWidth: 0.7))
    }

    private var scanOptions: some View {
        CNDetailSection(
            title: "扫描选项",
            summary: scanOptionsSummary,
            symbol: "slider.horizontal.3"
        ) {
            VStack(alignment: .leading, spacing: 14) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 20) {
                        scanOptionToggles
                        Spacer(minLength: 0)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        scanOptionToggles
                    }
                }

                Divider()

                workspaceArtifactScanOptions
            }
            .disabled(store.cleanupScanIsActive)
        }
    }

    private var workspaceArtifactScanOptions: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("项目与 Worktree 构建产物（手动授权）")
                        .font(.subheadline.weight(.semibold))
                    Text("只扫描你显式添加的目录内、带项目清单锚定的 node_modules / target / .build / .venv / .next / dist / build；绝不触碰源码或 .git。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button {
                    store.chooseOptedInWorkspaceRoots()
                } label: {
                    Label("添加工作区目录…", systemImage: "folder.badge.plus")
                }
                .controlSize(.small)
                .disabled(store.demoMode || store.cleanupScanIsActive)
            }

            HStack(spacing: 10) {
                Text("项目不活跃阈值")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Picker(
                    "项目不活跃阈值",
                    selection: Binding(
                        get: { store.projectArtifactMinimumInactiveDays },
                        set: { store.setProjectArtifactMinimumInactiveDays($0) }
                    )
                ) {
                    ForEach(ProjectArtifactScanConfiguration.supportedInactiveDayOptions, id: \.self) { days in
                        Text(CNL10n.format("%d 天", days)).tag(days)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .tint(nil)
                .frame(maxWidth: 320)
                Spacer(minLength: 0)
            }

            if let feedback = store.workspaceRootFeedbackMessage {
                InlineBanner(
                    title: store.workspaceRootFeedbackIsWarning ? "工作区目录未添加" : "工作区目录已更新",
                    detail: feedback,
                    kind: store.workspaceRootFeedbackIsWarning ? .warning : .info
                )
            }

            if store.optedInWorkspaceRoots.isEmpty {
                Text("尚未添加工作区目录；CleanNest 不会未经选择自动遍历主目录中的代码仓库。")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(store.optedInWorkspaceRoots, id: \.path) { root in
                        HStack(spacing: 8) {
                            Image(systemName: "folder")
                                .font(.caption)
                                .foregroundStyle(CNTheme.accent)
                            Text(CleanNestDisplayPath.abbreviatingCurrentHome(root.path))
                                .font(.caption.monospaced())
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 8)
                            Button {
                                store.removeOptedInWorkspaceRoot(root)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(CNL10n.format("移除工作区 %@", root.lastPathComponent))
                            .help("移除此工作区目录（不改动磁盘文件）")
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(CNTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var scanOptionToggles: some View {
        Toggle("检查媒体与重复文件", isOn: $store.includeMediaAndDuplicates)
            .toggleStyle(.switch)
            .accessibilityLabel(CNL10n.string("检查媒体与重复文件"))
            .help("只读取本机媒体元数据；只对同尺寸文件计算 SHA-256，不上传文件或哈希。")
        Toggle("检查应用缓存", isOn: $store.includeApplicationCaches)
            .toggleStyle(.switch)
            .accessibilityLabel(CNL10n.string("检查应用缓存"))
            .help("应用缓存不会自动勾选。")
    }

    private var scanOptionsSummary: String {
        var enabled = [
            store.includeMediaAndDuplicates ? CNL10n.string("媒体与重复文件") : nil,
            store.includeApplicationCaches ? CNL10n.string("应用缓存") : nil
        ].compactMap { $0 }
        if !store.optedInWorkspaceRoots.isEmpty {
            enabled.append(CNL10n.format("%d 个工作区目录（≥%d 天）", store.optedInWorkspaceRoots.count, store.projectArtifactMinimumInactiveDays))
        }
        return enabled.isEmpty
            ? CNL10n.string("仅检查安装包与归档")
            : CNL10n.format("已选：%@", enabled.joined(separator: "、"))
    }

    private var confirmationDetail: String {
        var parts = [CNL10n.format(
            "候选体积 %@，实际 APFS 释放量以清空废纸篓后为准。",
            CleanNestFormatting.bytes(store.selectedCleanupBytes)
        )]
        if store.selectedPersonalCleanupCount > 0 {
            parts.append(CNL10n.format(
                "其中 %d 项属于下载或个人媒体，请确认不再需要。",
                store.selectedPersonalCleanupCount
            ))
        }
        if store.selectedProjectArtifactCleanupCount > 0 {
            parts.append(CNL10n.format(
                "其中 %d 项为清单锚定的项目构建产物；仅移入废纸篓，不会改动项目源码或 .git。",
                store.selectedProjectArtifactCleanupCount
            ))
        }
        if store.selectedXcodeArchiveCleanupCount > 0 {
            parts.append(CNL10n.format(
                "其中 %d 项为 Xcode 发布归档（.xcarchive），包含 dSYM 崩溃符号化信息；请确认不再需要对应版本的线上崩溃符号化或重新导出。",
                store.selectedXcodeArchiveCleanupCount
            ))
        }
        if store.selectedDuplicateCleanupCount > 0 {
            parts.append(CNL10n.format(
                "%d 个重复副本会在移动前再次核验内容，并确保扫描时选定的保留副本仍存在。",
                store.selectedDuplicateCleanupCount
            ))
        }
        parts.append(CNL10n.string("所有项目移动前还会复核路径、身份和活跃状态。"))
        parts.append(CNL10n.string("这些内容可在清空废纸篓前恢复。"))
        return parts.joined(separator: " ")
    }
}

private struct CleanupReviewCard: View {
    @EnvironmentObject private var store: AppStore
    let items: [CleanupReviewItem]

    var body: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    CNIconTile(symbol: "checklist", tint: CNTheme.warning, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("需要逐项复核")
                            .font(.headline)
                        Text("只重试仍可使用原证据的项目；身份或路径变化必须重新扫描。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    StatusPill(
                        text: CNL10n.format("%d 项未移动", items.count),
                        symbol: "hand.raised",
                        style: .warning
                    )
                }

                Divider()

                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 8) {
                            Text(item.candidate.name)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            StatusPill(text: item.title, symbol: "exclamationmark.shield", style: .warning)
                            Spacer()
                            Button("诊断") {
                                store.lastTechnicalDetail = item.technicalDescription ?? item.detail
                                store.showTechnicalDetail()
                            }
                            .buttonStyle(.borderless)
                            .controlSize(.small)
                        }
                        Text(item.candidate.url.path.replacingOccurrences(
                            of: FileManager.default.homeDirectoryForCurrentUser.path,
                            with: "~"
                        ))
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        Text(item.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(item.guidance)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 8) {
                            if item.failureKind == .permissionDenied {
                                Button("打开权限设置") { store.openFullDiskAccessSettings() }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                            }
                            switch item.action {
                            case .retry:
                                Button {
                                    Task { await store.retryCleanupReview(item) }
                                } label: {
                                    if store.cleanupReviewRetryingID == item.id {
                                        StaticBusyIndicator().controlSize(.small)
                                    } else {
                                        Label("重试此项", systemImage: "arrow.clockwise")
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(store.isWorking || store.cleanupReviewRetryingID != nil)
                                .help("重新执行全部执行前安全检查，不会跳过活跃或身份复核")
                            case .rescan:
                                Button {
                                    Task { await store.scanCleanup() }
                                } label: {
                                    Label("重新扫描", systemImage: "arrow.clockwise")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(store.isWorking)
                            }
                        }
                    }
                    .padding(10)
                    .background(CNTheme.warning.opacity(0.055), in: RoundedRectangle(cornerRadius: 9))
                }
            }
        }
    }
}

private struct CleanupProcessingBasketBar: View {
    let summary: CleanupBasketSummary
    let disabled: Bool
    let onClear: () -> Void
    let onReview: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    basketSummarySection
                    Spacer(minLength: 8)
                    basketActionButtons
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 16) {
                        basketSummarySection
                        Spacer(minLength: 8)
                    }
                    HStack(spacing: 10) {
                        basketActionButtons
                        Spacer(minLength: 8)
                    }
                }
            }
            Text("本次只移入废纸篓；清空废纸篓后空间才会真正释放。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .cnLiquidGlass(cornerRadius: 16, interactive: true)
        .padding(.horizontal, CNTheme.pagePadding)
        .padding(.bottom, 14)
    }

    @ViewBuilder
    private var basketSummarySection: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(CNL10n.format("已选 %d 项", summary.selectedCount))
                .font(.system(size: 12.5, weight: .semibold))
            Text(CleanNestFormatting.bytes(summary.selectedBytes))
                .font(.system(size: 18, weight: .semibold))
                .tracking(-0.4)
                .monospacedMetric()
        }
        if summary.selectedCount > 0 {
            basketFact(
                "清空后的预估可用空间",
                CleanNestFormatting.bytes(summary.projectedFreeBytesAfterEmptyingTrash),
                symbol: "internaldrive"
            )
        }
    }

    @ViewBuilder
    private var basketActionButtons: some View {
        Button("清空选择", action: onClear)
            .cnGlassButton()
            .disabled(summary.selectedCount == 0)
        CNCeramicActionButton(
            title: CNL10n.string("复核并移到废纸篓…"),
            disabled: disabled,
            action: onReview
        )
        .help("只打开最终复核；不会在这一步移动文件")
    }

    private func basketFact(_ label: String, _ value: String, symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(CNTheme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(CNL10n.string(label)).font(.system(size: 11)).foregroundStyle(.secondary)
                Text(CNL10n.string(value)).font(.system(size: 12, weight: .semibold)).monospacedDigit().lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct CleanupScanSessionCard: View {
    let session: CleanupScanSession
    let mediaScanEnabled: Bool

    private let metricColumns = [GridItem(.adaptive(minimum: 155), spacing: 10)]
    private let evidenceColumns = [GridItem(.adaptive(minimum: 190), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .foregroundStyle(CNTheme.cyan)
                        .frame(width: 32, height: 32)
                        .background(CNTheme.cyan.opacity(0.11), in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("本次扫描会话")
                            .font(.headline)
                        Text("记下扫了哪里、看了多少文件、跳过了什么；结果本身不会删除文件。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    StatusPill(
                        text: CNL10n.format("%@/%@ 个位置可读", String(describing: session.checkedRootCount), String(describing: session.roots.count)),
                        symbol: "checklist",
                        style: session.roots.contains(where: { $0.status == .unsafe || $0.status == .unreadable }) ? .warning : .success
                    )
                }

                Divider()

                LazyVGrid(columns: metricColumns, alignment: .leading, spacing: 10) {
                    EvidenceMetric(
                        label: "已检查文件",
                        value: session.examinedFileCount.formatted(),
                        detail: "有界扫描，不会为凑数读取包内容",
                        symbol: "doc.text.magnifyingglass",
                        tint: CNTheme.cyan
                    )
                    EvidenceMetric(
                        label: "原始候选",
                        value: CNL10n.format("%d 项", session.candidateCount),
                        detail: "候选体积不等于已释放空间",
                        symbol: "shippingbox.and.arrow.backward",
                        tint: CNTheme.accent
                    )
                    EvidenceMetric(
                        label: "扫描耗时",
                        value: String(format: "%.2f 秒", session.elapsedSeconds),
                        detail: "高成本遍历在独立扫描进程中完成",
                        symbol: "timer",
                        tint: CNTheme.mint
                    )
                    EvidenceMetric(
                        label: "证据时间",
                        value: session.completedAt.formatted(date: .omitted, time: .shortened),
                        detail: session.completedAt.formatted(date: .abbreviated, time: .omitted),
                        symbol: "clock.badge.checkmark",
                        tint: CNTheme.mint
                    )
                }

                evidenceSectionTitle("检查位置")
                LazyVGrid(columns: evidenceColumns, alignment: .leading, spacing: 8) {
                    ForEach(session.roots) { root in
                        rootEvidence(root)
                    }
                }

                if !session.categories.isEmpty {
                    evidenceSectionTitle("本次扫描原始类别")
                    LazyVGrid(columns: evidenceColumns, alignment: .leading, spacing: 8) {
                        ForEach(session.categories) { category in
                            Label(
                                CNL10n.format("%@ %@ 项 · %@", String(describing: CNL10n.string(category.kind.displayName)), String(describing: category.count), String(describing: CleanNestFormatting.bytes(category.allocatedBytes))),
                                systemImage: category.kind.symbolName
                            )
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(9)
                            .background(CNTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }

                if !session.skips.isEmpty {
                    evidenceSectionTitle("安全跳过")
                    LazyVGrid(columns: evidenceColumns, alignment: .leading, spacing: 8) {
                        ForEach(session.skips) { skip in
                            Label(skipDescription(skip), systemImage: skipSymbol(skip.reason))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(9)
                                .background(CNTheme.warning.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }

                Text(mediaScanEnabled
                    ? "截图按常见中英文文件名识别；其他媒体按修改时间和体积进入候选。同一文件可同时具有重复证据，不要将分类数量直接相加。"
                    : "本次未启用媒体与重复文件分析；只检查桌面和下载中的安装包与归档。")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
    }

    private func evidenceSectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    private func rootEvidence(_ root: CleanupScanRootEvidence) -> some View {
        HStack(spacing: 9) {
            Image(systemName: rootStatusSymbol(root.status))
                .foregroundStyle(rootStatusTint(root.status))
            VStack(alignment: .leading, spacing: 2) {
                Text(root.name).font(.caption.weight(.semibold))
                Text(CNL10n.format("%@ · %@", root.pathHint, rootStatusLabel(root.status)))
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(CNTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
        .accessibilityElement(children: .combine)
    }

    private func rootStatusLabel(_ status: CleanupScanRootStatus) -> String {
        switch status {
        case .checked: return "已检查"
        case .missing: return "位置不存在"
        case .unreadable: return "当前不可读"
        case .unsafe: return "安全校验未通过"
        }
    }

    private func rootStatusSymbol(_ status: CleanupScanRootStatus) -> String {
        switch status {
        case .checked: return "checkmark.circle.fill"
        case .missing: return "minus.circle"
        case .unreadable: return "lock.circle"
        case .unsafe: return "exclamationmark.shield"
        }
    }

    private func rootStatusTint(_ status: CleanupScanRootStatus) -> Color {
        switch status {
        case .checked: return CNTheme.success
        case .missing: return .secondary
        case .unreadable: return CNTheme.warning
        case .unsafe: return CNTheme.danger
        }
    }

    private func skipDescription(_ skip: CleanupScanSkipEvidence) -> String {
        let label: String
        switch skip.reason {
        case .cloudPlaceholder: label = "云端文件尚未完整下载"
        case .symbolicLink: label = "符号链接不跟随"
        case .packageBoundary: label = "App/资料库包内容不展开"
        case .unreadable: label = "文件或目录当前不可读"
        case .depthLimit: label = "超出本轮有界深度"
        case .unsafeRoot: label = "根目录未通过安全检查"
        case .fileLimit: label = "达到本轮文件上限"
        case .hashLimit: label = "达到本轮哈希上限"
        }
        return "\(label) · \(skip.count)"
    }

    private func skipSymbol(_ reason: CleanupScanSkipReason) -> String {
        switch reason {
        case .cloudPlaceholder: return "icloud.and.arrow.down"
        case .symbolicLink: return "link.badge.plus"
        case .packageBoundary: return "shippingbox"
        case .unreadable: return "lock"
        case .depthLimit: return "arrow.down.to.line.compact"
        case .unsafeRoot: return "exclamationmark.shield"
        case .fileLimit, .hashLimit: return "gauge.with.dots.needle.67percent"
        }
    }
}

private struct MountedInstallerVolumesCard: View {
    let volumes: [MountedInstallerVolume]
    let ejectingID: String?
    let onEject: (MountedInstallerVolume) -> Void

    var body: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "externaldrive.badge.checkmark")
                        .foregroundStyle(CNTheme.warning)
                        .frame(width: 32, height: 32)
                        .background(CNTheme.warning.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("已挂载安装介质")
                            .font(.headline)
                        Text("与可删除的安装包分开管理；不会把 /Volumes 内容加入清理清单。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    StatusPill(text: CNL10n.format("%d 个", volumes.count), symbol: "externaldrive")
                }

                Divider()

                VStack(spacing: 0) {
                    ForEach(Array(volumes.enumerated()), id: \.element.id) { index, volume in
                        mountedVolumeRow(volume)
                        if index < volumes.count - 1 {
                            Divider().padding(.leading, 42)
                        }
                    }
                }
            }
        }
    }

    private func mountedVolumeRow(_ volume: MountedInstallerVolume) -> some View {
        HStack(spacing: 11) {
            CNIconTile(symbol: "externaldrive.fill", tint: CNTheme.warning, size: 32)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(volume.displayName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    StatusPill(
                        text: volume.sourceExists ? "原始包仍在" : "仅剩挂载卷",
                        symbol: volume.sourceExists ? "checkmark.circle" : "exclamationmark.triangle",
                        style: volume.sourceExists ? .success : .warning
                    )
                }
                Text(volume.mountURL.path)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(sourceDetail(volume))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }

            Spacer(minLength: 10)

            if let imageBytes = volume.imageBytes {
                Text(CleanNestFormatting.bytes(imageBytes))
                    .font(.caption.weight(.semibold))
                    .monospacedMetric()
                    .foregroundStyle(.secondary)
            }

            Button {
                onEject(volume)
            } label: {
                if ejectingID == volume.id {
                    StaticBusyIndicator().controlSize(.small)
                } else {
                    Label("推出…", systemImage: "eject")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(ejectingID != nil)
            .help("不删除原始安装包，只安全卸载当前磁盘映像")
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private func sourceDetail(_ volume: MountedInstallerVolume) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let source = volume.sourceURL.path.replacingOccurrences(of: home, with: "~")
        if volume.sourceExists {
            return CNL10n.format("原始安装包：%@；推出不会删除它。", source)
        }
        return CNL10n.format("原始路径已不存在：%@；推出后需重新下载才能再打开。", source)
    }
}

private struct EvidenceMetric: View {
    let label: String
    let value: String
    let detail: String
    let symbol: String
    let tint: Color

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(CNL10n.string(label))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(CNL10n.string(value))
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                Text(CNL10n.string(detail))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .accessibilityElement(children: .combine)
    }
}

private struct CleanupGroup: View {
    private static let autoExpandLimit = 24

    @EnvironmentObject private var store: AppStore
    let kind: CleanupKind
    let candidates: [CleanupCandidate]
    let isFiltering: Bool
    let onShowCandidateDetails: (CleanupCandidate) -> Void
    let onFocusCandidate: (CleanupCandidate) -> Void
    let onQuickLookCandidate: (CleanupCandidate) -> Void
    let onQuickLookURL: (URL, String) -> Void
    @State private var isExpanded: Bool
    @State private var pageIndex: Int
    @State private var confirmingGroupSelection = false

    private var effectiveExpanded: Bool {
        isFiltering || isExpanded
    }

    private var selectableCandidates: [CleanupCandidate] {
        candidates.filter(\.isSelectableInCleanupUI)
    }
    private var total: Int64 { candidates.reduce(0) { $0 + $1.allocatedBytes } }
    private var selectedCount: Int {
        selectableCandidates.reduce(0) { $0 + (store.selectedCleanupIDs.contains($1.id) ? 1 : 0) }
    }
    private var allSelected: Bool { !selectableCandidates.isEmpty && selectedCount == selectableCandidates.count }
    private var pageWindow: CleanupCandidatePageWindow {
        CleanupCandidatePageWindow(
            itemCount: candidates.count,
            requestedPageIndex: pageIndex
        )
    }
    private var visibleCandidates: [CleanupCandidate] {
        Array(candidates[pageWindow.range])
    }
    private var showsMediaClusters: Bool {
        kind == .screenshot || kind == .image || kind == .video || kind == .audio
    }
    private var mediaClusterLabels: [String] {
        guard showsMediaClusters else { return [] }
        let summary = CleanupMediaClusterSummary(candidates: candidates)
        let timeLabels: [(CleanupMediaTimeBucket, String)] = [
            (.recent, "近 30 天"),
            (.aging, "30–90 天"),
            (.old, "90 天以上"),
            (.unknown, "时间未知")
        ]
        let sizeLabels: [(CleanupMediaSizeBucket, String)] = [
            (.under100MB, "< 100 MB"),
            (.from100MBTo1GB, "100 MB–1 GB"),
            (.over1GB, "> 1 GB")
        ]
        return timeLabels.compactMap { bucket, label in
            guard let count = summary.timeCounts[bucket], count > 0 else { return nil }
            return "\(label) \(count)"
        } + sizeLabels.compactMap { bucket, label in
            guard let count = summary.sizeCounts[bucket], count > 0 else { return nil }
            return "\(label) \(count)"
        }
    }

    init(
        kind: CleanupKind,
        candidates: [CleanupCandidate],
        isFiltering: Bool = false,
        initialExpandedOverride: Bool? = nil,
        onShowCandidateDetails: @escaping (CleanupCandidate) -> Void,
        onFocusCandidate: @escaping (CleanupCandidate) -> Void,
        onQuickLookCandidate: @escaping (CleanupCandidate) -> Void,
        onQuickLookURL: @escaping (URL, String) -> Void
    ) {
        self.kind = kind
        self.candidates = candidates
        self.isFiltering = isFiltering
        self.onShowCandidateDetails = onShowCandidateDetails
        self.onFocusCandidate = onFocusCandidate
        self.onQuickLookCandidate = onQuickLookCandidate
        self.onQuickLookURL = onQuickLookURL
        _isExpanded = State(initialValue: initialExpandedOverride ?? (candidates.count <= Self.autoExpandLimit))
        _pageIndex = State(initialValue: 0)
    }

    var body: some View {
        SurfaceCard {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Button {
                        pageIndex = 0
                        isExpanded.toggle()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: kind.symbolName)
                                .foregroundStyle(CNTheme.accent)
                            Text(CNL10n.string(kind.displayName))
                                .font(.headline)
                                .lineLimit(1)
                                .layoutPriority(1)
                            StatusPill(text: CNL10n.format("%d 项", candidates.count), symbol: nil)
                                .fixedSize(horizontal: true, vertical: false)
                            Spacer(minLength: 6)
                            Text(CleanNestFormatting.bytes(total))
                                .font(.subheadline.weight(.semibold))
                                .monospacedMetric()
                                .fixedSize(horizontal: true, vertical: false)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .rotationEffect(.degrees(effectiveExpanded ? 90 : 0))
                        }
                        .contentShape(Rectangle())
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(CNL10n.format("%@，%d 项，%@", CNL10n.string(kind.displayName), candidates.count, CleanNestFormatting.bytes(total)))
                    .accessibilityHint(CNL10n.string(effectiveExpanded ? "收起分组" : "展开查看全部项目"))

                    if kind == .screenshot {
                        HStack(spacing: 6) {
                            Button {
                                store.setCleanupSelection(candidates, selected: !allSelected)
                            } label: {
                                Label(
                                    allSelected ? "取消全选" : "全选截图",
                                    systemImage: allSelected ? "checkmark.square.fill" : "checkmark.square"
                                )
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            Button {
                                store.invertCleanupSelection(candidates)
                            } label: {
                                Label("反选截图", systemImage: "arrow.triangle.2.circlepath")
                            }
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    } else if (kind == .logs || kind == .projectArtifact || kind == .xcodeArchive), !allSelected {
                        if !selectableCandidates.isEmpty {
                            Button {
                                confirmingGroupSelection = true
                            } label: {
                                Label(
                                    kind == .projectArtifact ? "选择冷缓存" : "选择本组…",
                                    systemImage: "checkmark.square"
                                )
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                    } else if !selectableCandidates.isEmpty {
                        Button {
                            store.setCleanupSelection(selectableCandidates, selected: !allSelected)
                        } label: {
                            Label(
                                allSelected ? "取消全选" : "全选本组",
                                systemImage: allSelected ? "checkmark.square.fill" : "checkmark.square"
                            )
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }

                if kind == .logs {
                    Text(CNL10n.string(CleanupLogPresentation().groupSummary))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 9)
                } else if kind == .projectArtifact {
                    Text("仅扫描已手动授权工作区中带清单锚定的构建产物；默认不勾选，已跳过符号链接与活跃进程占用文件，绝不触碰源码或 .git。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 9)
                } else if kind == .xcodeArchive {
                    InlineBanner(
                        title: "删除归档会影响 dSYM 崩溃符号化",
                        detail: "Xcode 归档（.xcarchive）包含线上崩溃解析所需的 dSYM 符号与发布产物。本组严格默认不勾选、永不自动推荐；移入废纸篓前请先在 Xcode Organizer 核对版本与构建日期。",
                        kind: .warning
                    )
                    .padding(.top, 9)
                }

                if showsMediaClusters, !mediaClusterLabels.isEmpty {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 112), spacing: 7)],
                        alignment: .leading,
                        spacing: 7
                    ) {
                        ForEach(mediaClusterLabels, id: \.self) { label in
                            Text(label)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(CNTheme.mint.opacity(0.08), in: Capsule())
                        }
                    }
                    .padding(.top, 9)
                    .accessibilityLabel(CNL10n.format("媒体时间与体积分组：%@", mediaClusterLabels.joined(separator: "，")))
                }

                if effectiveExpanded {
                    Divider()
                        .padding(.top, 10)

                    VStack(spacing: 0) {
                        ForEach(visibleCandidates) { candidate in
                            CleanupRow(
                                candidate: candidate,
                                onShowDetails: { onShowCandidateDetails(candidate) },
                                onFocus: { onFocusCandidate(candidate) },
                                onQuickLook: { onQuickLookCandidate(candidate) },
                                onQuickLookURL: onQuickLookURL
                            )
                            if candidate.id != visibleCandidates.last?.id {
                                Divider().padding(.leading, 38)
                            }
                        }
                    }

                    if pageWindow.pageCount > 1 {
                        Divider()
                        cleanupPagination
                    }
                }
            }
        }
        .onChange(of: candidates.count) { _, _ in
            pageIndex = pageWindow.pageIndex
        }
        .alert(
            kind == .xcodeArchive
                ? CNL10n.string("选择本组 Xcode 发布归档？")
                : (kind == .projectArtifact ? CNL10n.string("选择本组项目构建产物？") : CNL10n.string("选择本组应用日志？")),
            isPresented: $confirmingGroupSelection
        ) {
            Button("取消", role: .cancel) { }
            Button("选择本组") {
                store.setCleanupSelection(selectableCandidates, selected: true)
            }
        } message: {
            if kind == .xcodeArchive {
                Text(CNL10n.format(
                    "本组 %d 项均为 Xcode .xcarchive 归档，移走其中的 dSYM 调试符号可能导致无法符号化历史线上崩溃。确认后仍可在最终复核时取消。",
                    selectableCandidates.count
                ))
            } else if kind == .projectArtifact {
                Text(CNL10n.format(
                    "本组 %d 项均为清单锚定的项目构建产物。请先留意带有“Git 有未提交更改”标记的项目，确认后仍可在最终复核时取消。",
                    selectableCandidates.count
                ))
            } else {
                Text(CNL10n.format(
                    "本组 %d 项均为应用日志。确认不再需要这些历史诊断记录后再选择；仍可在最终复核时取消。",
                    selectableCandidates.count
                ))
            }
        }
    }

    private var cleanupPagination: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                paginationExplanation
                Spacer(minLength: 12)
                paginationControls
            }
            VStack(alignment: .leading, spacing: 9) {
                paginationExplanation
                paginationControls
            }
        }
        .padding(.top, 10)
    }

    private var paginationExplanation: some View {
        Text(
            CNL10n.format(
                "当前显示 %d–%d / %d 项。为避免大型列表卡住，每页最多加载 %d 项。",
                pageWindow.displayedStartNumber,
                pageWindow.displayedEndNumber,
                candidates.count,
                pageWindow.pageSize
            )
        )
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var paginationControls: some View {
        HStack(spacing: 8) {
            Button {
                pageIndex = max(0, pageWindow.pageIndex - 1)
            } label: {
                Label(CNL10n.string("上一页"), systemImage: "chevron.left")
            }
            .disabled(!pageWindow.hasPreviousPage)

            Text(CNL10n.format("第 %d / %d 页", pageWindow.pageIndex + 1, pageWindow.pageCount))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)

            Button {
                pageIndex = min(pageWindow.pageCount - 1, pageWindow.pageIndex + 1)
            } label: {
                Label(CNL10n.string("下一页"), systemImage: "chevron.right")
            }
            .disabled(!pageWindow.hasNextPage)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}

private struct CleanupRow: View {
    @EnvironmentObject private var store: AppStore
    let candidate: CleanupCandidate
    let onShowDetails: () -> Void
    let onFocus: () -> Void
    let onQuickLook: () -> Void
    let onQuickLookURL: (URL, String) -> Void
    @State private var canQuickLook = false

    private var showsRichThumbnail: Bool {
        FilePreviewSafetyPolicy.supportsRichThumbnail(for: candidate.url)
    }

    private var mayOfferQuickLook: Bool {
        candidate.kind.isPersonalFile || candidate.kind == .logs || showsRichThumbnail
    }

    private var isSelected: Binding<Bool> {
        Binding(
            get: { candidate.isSelectableInCleanupUI && store.selectedCleanupIDs.contains(candidate.id) },
            set: { selected in
                store.setCleanupSelection([candidate], selected: selected)
            }
        )
    }

    private var aiAdvice: CleanupAIAdvice? { store.aiAdvice(for: candidate) }
    private var learnedPreference: LearnedCleanupPreference? {
        store.learnedCleanupPreference(for: candidate)
    }
    private var learningSignal: CleanupLearningSignal? {
        store.cleanupLearningSignal(for: candidate)
    }
    private var ruleProposal: CleanupRuleProposal? {
        store.cleanupRuleProposal(for: candidate)
    }

    var body: some View {
        HStack(spacing: 11) {
            if candidate.isSelectableInCleanupUI {
                Toggle("", isOn: isSelected)
                    .labelsHidden()
                    .toggleStyle(.checkbox)
                    .accessibilityLabel(CNL10n.format("选择 %@", candidate.name))
            } else if candidate.projectArtifactEvidence?.activityTier == .hot {
                Image(systemName: "lock.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(CNTheme.success)
                    .frame(width: 18, height: 18)
                    .accessibilityLabel(ADELocalizedCopy.projectArtifactTierLabel(.hot))
            } else {
                Image(systemName: "questionmark.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .accessibilityLabel(ADELocalizedCopy.projectArtifactTierLabel(.unknown))
            }

            if showsRichThumbnail {
                if canQuickLook {
                    Button(action: onQuickLook) {
                        LazyFileThumbnailView(
                            url: candidate.url,
                            fallbackSymbol: candidate.kind.symbolName,
                            tint: CNTheme.accent,
                            size: 36,
                            cornerRadius: 7
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(CNL10n.format("快速查看 %@", candidate.name))
                    .help(CNL10n.string("快速查看（空格）"))
                } else {
                    LazyFileThumbnailView(
                        url: candidate.url,
                        fallbackSymbol: candidate.kind.symbolName,
                        tint: CNTheme.accent,
                        size: 36,
                        cornerRadius: 7
                    )
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 7) {
                        Text(candidate.name)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        StatusPill(
                            text: reviewStatus.text,
                            symbol: reviewStatus.symbol,
                            style: reviewStatus.style
                        )
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(candidate.name)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        StatusPill(
                            text: reviewStatus.text,
                            symbol: reviewStatus.symbol,
                            style: reviewStatus.style
                        )
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
                Text(candidate.url.path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~"))
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(CNL10n.format(
                    "%@ · %@",
                    CNL10n.string(candidate.logPresentation?.rowSummary ?? candidate.detail),
                    CNL10n.age(CleanNestFormatting.age(from: candidate.modifiedAt))
                ))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                if let archive = candidate.xcodeArchiveEvidence {
                    HStack(spacing: 6) {
                        StatusPill(
                            text: archive.appName,
                            symbol: "app.badge",
                            style: .neutral
                        )
                        if let version = archive.formattedVersion {
                            StatusPill(
                                text: CNL10n.format("版本 %@", version),
                                symbol: "tag",
                                style: .neutral
                            )
                        }
                        if let creationDate = archive.creationDate {
                            StatusPill(
                                text: creationDate.formatted(date: .abbreviated, time: .shortened),
                                symbol: "calendar",
                                style: .neutral
                            )
                        }
                        StatusPill(
                            text: archive.containsDSYMs ? "含 dSYM · 影响崩溃符号化" : "归档产物 · 请核对 dSYM",
                            symbol: "exclamationmark.triangle",
                            style: .warning
                        )
                    }
                    .padding(.top, 1)
                }
                if let artifact = candidate.projectArtifactEvidence {
                    let tier = artifact.activityTier
                    let tierPillStyle: StatusPill.Style = {
                        switch tier {
                        case .hot: return .success
                        case .dormant: return .neutral
                        case .unknown, nil: return .warning
                        }
                    }()
                    let tierPillSymbol: String = {
                        switch tier {
                        case .hot: return "lock.fill"
                        case .dormant: return "snowflake"
                        case .unknown, nil: return "questionmark.circle"
                        }
                    }()
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            StatusPill(
                                text: ADELocalizedCopy.projectArtifactTierLabel(tier),
                                symbol: tierPillSymbol,
                                style: tierPillStyle
                            )
                            .fixedSize(horizontal: true, vertical: false)
                            StatusPill(
                                text: "\(artifact.ecosystem.rawValue) · \(artifact.manifestFilename)",
                                symbol: "doc.text",
                                style: .neutral
                            )
                            .fixedSize(horizontal: true, vertical: false)
                            if let lastCommit = artifact.lastCommitAt {
                                let commitDays = max(0, Int(Date().timeIntervalSince(lastCommit) / 86_400))
                                StatusPill(
                                    text: CNL10n.format("最近提交 %@ 天前", String(describing: commitDays)),
                                    symbol: "clock",
                                    style: .neutral
                                )
                                .fixedSize(horizontal: true, vertical: false)
                            }
                            if artifact.isGitWorktree {
                                StatusPill(
                                    text: "Git Worktree",
                                    symbol: "arrow.triangle.branch",
                                    style: .neutral
                                )
                                .fixedSize(horizontal: true, vertical: false)
                            }
                            if artifact.gitStatus == .dirty {
                                StatusPill(
                                    text: "Git 有未提交更改",
                                    symbol: "exclamationmark.triangle",
                                    style: .warning
                                )
                                .fixedSize(horizontal: true, vertical: false)
                            } else if artifact.gitStatus == .clean {
                                StatusPill(
                                    text: "Git 工作区干净",
                                    symbol: "checkmark.circle",
                                    style: .success
                                )
                                .fixedSize(horizontal: true, vertical: false)
                            }
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                StatusPill(
                                    text: ADELocalizedCopy.projectArtifactTierLabel(tier),
                                    symbol: tierPillSymbol,
                                    style: tierPillStyle
                                )
                                .fixedSize(horizontal: true, vertical: false)
                                StatusPill(
                                    text: "\(artifact.ecosystem.rawValue) · \(artifact.manifestFilename)",
                                    symbol: "doc.text",
                                    style: .neutral
                                )
                                .fixedSize(horizontal: true, vertical: false)
                            }
                            HStack(spacing: 6) {
                                if let lastCommit = artifact.lastCommitAt {
                                    let commitDays = max(0, Int(Date().timeIntervalSince(lastCommit) / 86_400))
                                    StatusPill(
                                        text: CNL10n.format("最近提交 %@ 天前", String(describing: commitDays)),
                                        symbol: "clock",
                                        style: .neutral
                                    )
                                    .fixedSize(horizontal: true, vertical: false)
                                }
                                if artifact.isGitWorktree {
                                    StatusPill(
                                        text: "Git Worktree",
                                        symbol: "arrow.triangle.branch",
                                        style: .neutral
                                    )
                                    .fixedSize(horizontal: true, vertical: false)
                                }
                                if artifact.gitStatus == .dirty {
                                    StatusPill(
                                        text: "Git 有未提交更改",
                                        symbol: "exclamationmark.triangle",
                                        style: .warning
                                    )
                                    .fixedSize(horizontal: true, vertical: false)
                                } else if artifact.gitStatus == .clean {
                                    StatusPill(
                                        text: "Git 工作区干净",
                                        symbol: "checkmark.circle",
                                        style: .success
                                    )
                                    .fixedSize(horizontal: true, vertical: false)
                                }
                            }
                        }
                    }
                    .padding(.top, 1)
                }
                if let duplicate = candidate.duplicateEvidence {
                    Label(
                        CNL10n.format("保留副本：%@ · 本组 %@ 份", String(describing: redactedPath(duplicate.retainedURL)), String(describing: duplicate.groupFileCount)),
                        systemImage: "checkmark.shield"
                    )
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(CNTheme.success)
                    .lineLimit(2)
                    .help("移动前会重新计算候选与这份保留副本的完整 SHA-256")
                } else if candidate.kind == .duplicate {
                    Label("未找到可验证的保留副本；本项不会通过执行前重验", systemImage: "exclamationmark.shield")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(CNTheme.warning)
                }
                if let advice = aiAdvice {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        StatusPill(
                            text: aiAdviceLabel(advice),
                            symbol: aiAdviceSymbol(advice),
                            style: aiAdviceStyle(advice)
                        )
                        Text(CNL10n.string(advice.reason))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                    .padding(.top, 2)
                }
                if let learnedPreference {
                    HStack(spacing: 7) {
                        StatusPill(
                            text: learnedPreference == .preferKeep ? "已记住：优先保留" : "已记住：优先清理",
                            symbol: learnedPreference == .preferKeep ? "hand.raised" : "sparkles",
                            style: learnedPreference == .preferKeep ? .warning : .success
                        )
                        Text(learningDetail)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 1)
                } else if let ruleProposal {
                    HStack(spacing: 7) {
                        StatusPill(
                            text: ruleProposal.state == .pending ? "待审核规则" : "规则已暂停",
                            symbol: ruleProposal.state == .pending ? "doc.badge.clock" : "pause.circle",
                            style: ruleProposal.state == .pending ? .warning : .neutral
                        )
                        Text("不会自动改变排序；到“清理习惯”页启用后才生效")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 1)
                }
            }

            Spacer(minLength: 10)

            VStack(alignment: .trailing, spacing: 5) {
                Text(CleanNestFormatting.bytes(candidate.allocatedBytes))
                    .font(.subheadline.weight(.semibold))
                    .monospacedMetric()
                if candidate.isSelectableInCleanupUI {
                    Text("移到废纸篓")
                        .font(.caption2)
                        .foregroundStyle(CNTheme.success)
                } else if candidate.projectArtifactEvidence?.activityTier == .hot {
                    Text("已自动保护")
                        .font(.caption2)
                        .foregroundStyle(CNTheme.success)
                } else {
                    Text("仅供查看")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Button("查看详情", action: onShowDetails)
                    .buttonStyle(.borderless)
                    .controlSize(.small)
            }

            Group {
                if canQuickLook {
                    Button(action: onQuickLook) {
                        Image(systemName: "eye")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(CNL10n.format("快速查看 %@", candidate.name))
                    .help(CNL10n.string("快速查看（空格）"))
                } else {
                    Color.clear
                        .accessibilityHidden(true)
                }
            }
            .frame(width: 24, height: 22, alignment: .center)

            Button {
                store.revealInFinder(candidate.url)
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.borderless)
            .frame(width: 24, height: 22, alignment: .center)
            .accessibilityLabel(CNL10n.string("在 Finder 中显示"))
            .help("在 Finder 中显示")

            Menu {
                candidateActionMenuContent
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel(CNL10n.string("更多操作"))
            .help("更多操作（与右键菜单同源）")
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering, canQuickLook { onFocus() }
        }
        .onTapGesture {
            if canQuickLook { onFocus() }
            if candidate.isSelectableInCleanupUI {
                store.toggleCleanup(candidate)
            }
        }
        .task(id: candidate.url) {
            guard mayOfferQuickLook else {
                canQuickLook = false
                return
            }
            let url = candidate.url
            canQuickLook = await Task.detached(priority: .utility) {
                FilePreviewSafetyPolicy.evaluate(url: url).allowedURL != nil
            }.value
        }
        .contextMenu {
            candidateActionMenuContent
        }
    }

    @ViewBuilder
    private var candidateActionMenuContent: some View {
        if canQuickLook {
            Button("快速查看", action: onQuickLook)
        }
        if let duplicate = candidate.duplicateEvidence {
            Button("快速查看保留副本") {
                onQuickLookURL(duplicate.retainedURL, duplicate.retainedURL.lastPathComponent)
            }
        }
        Button("查看详情", action: onShowDetails)
        Divider()
        Button("在 Finder 中显示") { store.revealInFinder(candidate.url) }
        if candidate.isSelectableInCleanupUI {
            Divider()
            Button(store.selectedCleanupIDs.contains(candidate.id) ? "取消选择" : "选择") {
                store.toggleCleanup(candidate)
            }
        } else {
            Divider()
            Text("当前处于保护状态，不可勾选")
        }
        Divider()
        learningMenuContent
    }

    @ViewBuilder
    private var learningMenuContent: some View {
        Button {
            store.rememberCleanupPreference(candidate, preference: .preferCleanup)
        } label: {
            Label("提议：以后优先清理", systemImage: "sparkles")
        }
        Button {
            store.rememberCleanupPreference(candidate, preference: .preferKeep)
        } label: {
            Label("提议：以后优先保留", systemImage: "hand.raised")
        }
        if ruleProposal != nil {
            Divider()
            Button {
                store.selection = .evolution
            } label: {
                Label("打开规则审核", systemImage: "checklist")
            }
            Button {
                store.forgetCleanupPreference(candidate)
            } label: {
                Label("撤销这条提案/规则", systemImage: "arrow.uturn.backward")
            }
        }
    }

    private var learningDetail: String {
        guard let signal = learningSignal else { return "" }
        if signal.explicitPreference != nil { return CNL10n.string("来自你的明确判断") }
        if signal.successfulCleanupCount > 0 {
            return CNL10n.format("你曾安全清理 %@ 次", String(describing: signal.successfulCleanupCount))
        }
        return CNL10n.string("本机记录")
    }

    private func redactedPath(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        guard path == home || path.hasPrefix(home + "/") else { return path }
        return "~" + String(path.dropFirst(home.count))
    }

    private var reviewStatus: (text: String, symbol: String, style: StatusPill.Style) {
        if candidate.duplicateEvidence != nil {
            return ("字节完全相同", "checkmark.seal", .success)
        }
        switch candidate.kind {
        case .duplicate:
            return ("字节完全相同", "checkmark.seal", .success)
        case .installer:
            return ("下载安装介质", "externaldrive", .warning)
        case .archive:
            return ("资料归档 · 需复核", "archivebox", .warning)
        case .screenshot:
            return ("截图 · 可批量选择", "camera.viewfinder", .warning)
        case .image, .video, .audio:
            return ("个人媒体 · 手动选择", "hand.raised", .warning)
        case .logs:
            return ("手动确认", "eye", .warning)
        case .projectArtifact:
            return ("构建产物 · 手动确认", "folder.badge.gearshape", .warning)
        case .xcodeArchive:
            return ("手动复核 · 含 dSYM 风险", "exclamationmark.triangle", .warning)
        default:
            return candidate.isRecommended
                ? ("通常可重新生成", "checkmark.shield", .success)
                : ("需要查看", "eye", .warning)
        }
    }

    private func aiAdviceLabel(_ advice: CleanupAIAdvice) -> String {
        let verdict: String
        switch advice.verdict {
        case .reclaimable: verdict = CNL10n.string("适合清理")
        case .review: verdict = CNL10n.string("建议检查")
        case .keep: verdict = CNL10n.string("建议保留")
        }
        return CNL10n.format("AI 优先 %@：%@", String(describing: advice.priority), verdict)
    }

    private func aiAdviceSymbol(_ advice: CleanupAIAdvice) -> String {
        switch advice.verdict {
        case .reclaimable: return "sparkles"
        case .review: return "eye"
        case .keep: return "hand.raised"
        }
    }

    private func aiAdviceStyle(_ advice: CleanupAIAdvice) -> StatusPill.Style {
        switch advice.risk {
        case .low: return .success
        case .medium: return .warning
        case .high: return .danger
        }
    }
}

private struct CleanupCandidateDetailView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let candidate: CleanupCandidate
    @State private var previewOwnerID = UUID()
    @State private var canQuickLook = false

    private var showsRichThumbnail: Bool {
        FilePreviewSafetyPolicy.supportsRichThumbnail(for: candidate.url)
    }

    private var isSelected: Binding<Bool> {
        Binding(
            get: { candidate.isSelectableInCleanupUI && store.selectedCleanupIDs.contains(candidate.id) },
            set: { selected in
                store.setCleanupSelection([candidate], selected: selected)
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top, spacing: 12) {
                        if showsRichThumbnail {
                            Button {
                                QuickLookPreviewController.shared.togglePreview(
                                    url: candidate.url,
                                    title: candidate.name,
                                    ownerID: previewOwnerID
                                )
                            } label: {
                                LazyFileThumbnailView(
                                    url: candidate.url,
                                    fallbackSymbol: candidate.kind.symbolName,
                                    tint: CNTheme.accent,
                                    size: 52,
                                    cornerRadius: 10
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(CNL10n.format("快速查看 %@", candidate.name))
                            .help(CNL10n.string("快速查看（空格）"))
                        } else {
                            CNIconTile(symbol: candidate.kind.symbolName, tint: CNTheme.accent, size: 40)
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            Text(candidate.name)
                                .font(.title2.weight(.semibold))
                            Text(CNL10n.string(candidate.kind.displayName))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(CleanNestFormatting.bytes(candidate.allocatedBytes))
                            .font(.title3.weight(.semibold))
                            .monospacedMetric()
                    }

                    Text(CleanNestDisplayPath.abbreviatingCurrentHome(candidate.url.path))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)

                    if let presentation = candidate.logPresentation {
                        detailSection(
                            title: "这是什么？",
                            text: presentation.what,
                            symbol: "doc.text"
                        )
                        detailSection(
                            title: "为什么列为候选？",
                            text: presentation.reason,
                            symbol: "checklist"
                        )
                        detailSection(
                            title: "处理后有什么影响？",
                            text: presentation.impact,
                            symbol: "arrow.right.circle"
                        )
                        detailSection(
                            title: "如何恢复？",
                            text: presentation.recovery,
                            symbol: "arrow.uturn.backward.circle"
                        )
                    } else if let archive = candidate.xcodeArchiveEvidence {
                        detailSection(
                            title: "Xcode 归档元信息",
                            text: CNL10n.format(
                                "应用：%@ · 版本：%@ · 构建时间：%@ · 分配体积：%@",
                                archive.appName,
                                archive.formattedVersion ?? CNL10n.string("未知"),
                                archive.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? CNL10n.string("未知"),
                                CleanNestFormatting.bytes(candidate.allocatedBytes)
                            ),
                            symbol: "archivebox.fill"
                        )
                        detailSection(
                            title: "dSYM 崩溃符号化警示",
                            text: archive.dsymWarning,
                            symbol: "exclamationmark.triangle"
                        )
                        detailSection(
                            title: "如何恢复？",
                            text: "CleanNest 会将此 .xcarchive 整包移入当前用户废纸篓并记录设备与 inode 身份；清空废纸篓前可随时在清理页一键放回原位置。",
                            symbol: "arrow.uturn.backward.circle"
                        )
                    } else if let artifact = candidate.projectArtifactEvidence {
                        detailSection(
                            title: "清单锚定与安全范围",
                            text: CNL10n.format(
                                "在已授权工作区 %@ 下匹配 %@ 清单 %@ 与同级构建目录 %@。CleanNest 仅处理此构建目录，绝不触碰项目源码或 .git。",
                                CleanNestDisplayPath.abbreviatingCurrentHome(artifact.workspaceRoot.path),
                                artifact.ecosystem.rawValue,
                                artifact.manifestFilename,
                                artifact.artifactDirectoryName
                            ),
                            symbol: "checkmark.shield"
                        )
                        detailSection(
                            title: "项目活跃度与 Git 状态",
                            text: projectArtifactStatusDetail(artifact),
                            symbol: "clock.badge.checkmark"
                        )
                        detailSection(
                            title: "如何重建与恢复？",
                            text: CNL10n.format(
                                "此目录会先移入当前用户废纸篓并记录设备与 inode 身份，清空废纸篓前可随时放回原位；清空后可通过 %@ 重新生成。",
                                CNL10n.string(artifact.ecosystem.rebuildHint)
                            ),
                            symbol: "arrow.uturn.backward.circle"
                        )
                    } else {
                        detailSection(
                            title: "项目说明",
                            text: candidate.detail,
                            symbol: "info.circle"
                        )
                        if let duplicate = candidate.duplicateEvidence {
                            VStack(alignment: .leading, spacing: 8) {
                                detailSection(
                                    title: "重复文件保留证明",
                                    text: CNL10n.format(
                                        "已通过本机 SHA-256 核验与 %@ 字节完全一致（本组共 %d 份）。清理前将再次复核保留副本存在且未改动。",
                                        CleanNestDisplayPath.abbreviatingCurrentHome(duplicate.retainedURL.path),
                                        duplicate.groupFileCount
                                    ),
                                    symbol: "checkmark.shield"
                                )
                                Button {
                                    QuickLookPreviewController.shared.togglePreview(
                                        url: duplicate.retainedURL,
                                        title: duplicate.retainedURL.lastPathComponent,
                                        ownerID: previewOwnerID
                                    )
                                } label: {
                                    Label("快速查看保留副本", systemImage: "eye")
                                }
                                .controlSize(.small)
                            }
                        }
                        detailSection(
                            title: "如何恢复？",
                            text: "CleanNest 会将此项目移入当前用户废纸篓并记录精确身份；清空废纸篓前可随时在清理页一键放回原位置。",
                            symbol: "arrow.uturn.backward.circle"
                        )
                    }
                }
                .padding(24)
            }

            Divider()

            HStack(spacing: 12) {
                if candidate.isSelectableInCleanupUI {
                    Toggle("选择此项目", isOn: isSelected)
                        .toggleStyle(.checkbox)
                } else if candidate.projectArtifactEvidence?.activityTier == .hot {
                    HStack(spacing: 8) {
                        StatusPill(
                            text: ADELocalizedCopy.projectArtifactTierLabel(.hot),
                            symbol: "lock.fill",
                            style: .success
                        )
                        .fixedSize(horizontal: true, vertical: false)
                        Text("已自动保护，不可在此勾选或清理")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    HStack(spacing: 8) {
                        StatusPill(
                            text: ADELocalizedCopy.projectArtifactTierLabel(candidate.projectArtifactEvidence?.activityTier),
                            symbol: "questionmark.circle",
                            style: .warning
                        )
                        .fixedSize(horizontal: true, vertical: false)
                        Text("活跃度未知，仅作只读查看")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
                if canQuickLook {
                    Button {
                        QuickLookPreviewController.shared.togglePreview(
                            url: candidate.url,
                            title: candidate.name,
                            ownerID: previewOwnerID
                        )
                    } label: {
                        Label("快速查看", systemImage: "eye")
                    }
                    .help(CNL10n.string("快速查看（空格）"))
                }
                Button("在 Finder 中显示") {
                    store.revealInFinder(candidate.url)
                }
                Button("完成") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(minWidth: 560, idealWidth: 620, minHeight: 600, idealHeight: 660)
        .task(id: candidate.url) {
            let url = candidate.url
            canQuickLook = await Task.detached(priority: .utility) {
                FilePreviewSafetyPolicy.evaluate(url: url).allowedURL != nil
            }.value
        }
        .quickLookSpaceHandler(
            url: canQuickLook ? candidate.url : nil,
            title: candidate.name
        )
        .onDisappear {
            QuickLookPreviewController.shared.dismiss(ownerID: previewOwnerID)
        }
    }

    private func projectArtifactStatusDetail(_ artifact: ProjectArtifactEvidence) -> String {
        let inactiveSummary = artifact.inactiveDays.map {
            CNL10n.format("项目内最新源码/配置文件已 %d 天未变动。", $0)
        } ?? CNL10n.string("已按源码修改时间完成不活跃校验。")
        let gitSummary: String
        switch artifact.gitStatus {
        case .dirty:
            gitSummary = CNL10n.string("只读检测显示所属 Git 仓库存在未提交或未跟踪更改（检测过程未修改任何 Git 状态）。")
        case .clean:
            gitSummary = CNL10n.string("只读检测显示所属 Git 仓库当前工作区干净。")
        case .notGitRepository:
            gitSummary = CNL10n.string("未检测到所属 Git 仓库。")
        case .unavailable:
            gitSummary = CNL10n.string("本次未能读取 Git 状态；未改动仓库文件。")
        }
        let worktreeNote = artifact.isGitWorktree
            ? CNL10n.string("该目录属于 Git Worktree。")
            : ""
        let tierSummary = CNL10n.format(
            "热冷分层：%@。",
            ADELocalizedCopy.projectArtifactTierLabel(artifact.activityTier)
        )
        let commitSummary: String = {
            guard let lastCommit = artifact.lastCommitAt else { return "" }
            let days = max(0, Int(Date().timeIntervalSince(lastCommit) / 86_400))
            return CNL10n.format("最近一次 Git 提交距今 %@ 天。", String(describing: days))
        }()
        let reasonLines = (artifact.tierReasons ?? [])
            .map { ADELocalizedCopy.projectArtifactTierReason($0) }
            .joined(separator: " ")
        return [tierSummary, inactiveSummary, commitSummary, worktreeNote, gitSummary, reasonLines]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private func detailSection(title: String, text: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(CNL10n.string(title), systemImage: symbol)
                .font(.headline)
            Text(CNL10n.string(text))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(CNTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct LocalAIAdviceCard: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        CNDetailSection(
            title: "本机 AI 分析",
            summary: aiSummary,
            symbol: "brain.head.profile"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("只读分析，不会改动你的选择")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 12)
                    if store.localAIIsReady {
                        StatusPill(text: store.localAIModelDisplayName, symbol: "cpu", style: .success)
                            .lineLimit(1)
                            .frame(maxWidth: 180)
                    }
                    actionButton
                }

                switch store.cleanupAIPhase {
                case .analyzing:
                    HStack(spacing: 9) {
                        StaticBusyIndicator().controlSize(.small)
                        Text(CNL10n.format("%@ 正在判断体积最大的 %d 项…", store.localAIModelDisplayName, min(store.cleanupCandidates.count, CleanupAIRequestBuilder.maximumCandidates)))
                            .font(.subheadline)
                        Spacer()
                    }
                    .padding(.vertical, 4)
                case .failed(let message):
                    InlineBanner(
                        title: "AI 建议暂时不可用",
                        detail: message + " 普通扫描结果仍然有效。",
                        kind: .warning
                    )
                case .completed, .idle:
                    analysisContent
                }
            }
        }
    }

    private var aiSummary: String {
        if let analysis = store.cleanupAIAnalysis {
            return CNL10n.format("已分析 %@ 项", String(describing: analysis.requestedCount))
        }
        if store.localAIIsReady { return CNL10n.format("可用：%@", String(describing: store.localAIModelDisplayName)) }
        return "未连接时仍可正常清理"
    }

    @ViewBuilder
    private var actionButton: some View {
        if store.localAIIsReady {
            Button(store.cleanupAIAnalysis == nil ? "用本机 AI 分析" : "重新分析") {
                Task { await store.analyzeCleanupWithLocalAI() }
            }
            .buttonStyle(.borderedProminent)
            .disabled(store.cleanupAIPhase.isBusy)
        } else if store.localAIServiceState.isBusy {
            StaticBusyIndicator().controlSize(.small)
        } else {
            Button("在设置中连接") { store.openSettings(.localAI) }
        }
    }

    @ViewBuilder
    private var analysisContent: some View {
        if let analysis = store.cleanupAIAnalysis {
            Divider()
            Text(analysis.summary)
                .font(.subheadline.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                StatusPill(
                    text: CNL10n.format("已分析 %@ 项", String(describing: analysis.requestedCount)),
                    symbol: "checkmark.circle",
                    style: .success
                )
                if store.cleanupCandidates.count > analysis.requestedCount {
                    Text("优先覆盖体积最大的项目")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            AIFeedbackControl(feedback: store.cleanupAIFeedback) { helpful in
                store.recordCleanupAIFeedback(helpful: helpful)
            }
            ForEach(Array(analysis.cautions.enumerated()), id: \.offset) { _, caution in
                Label(caution, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            Text(localAIEmptyDetail)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var localAIEmptyDetail: String {
        switch store.localAIServiceState {
        case .disabled:
            return "本机 AI 已关闭；普通规则扫描仍可独立使用。"
        case .ready:
            return "让你选择的本机模型根据类型、体积和修改时间补充清理顺序与风险说明。"
        case .checking:
            return "正在检测本机模型服务。"
        case .starting:
            return "模型正在载入，完成后即可分析。"
        case .stopping:
            return "模型正在停止；普通规则扫描不受影响。"
        case .unchecked:
            return "尚未检测本机模型，可前往设置连接。"
        case .unavailable(let detail):
            return detail
        }
    }
}

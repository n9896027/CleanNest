import AppKit
import SwiftUI
import CleanNestCore

struct LocalPortRadarView: View {
    @EnvironmentObject private var store: AppStore
    @State private var copiedEntryID: String?
    @State private var hoveredEntryID: String?

    private var snapshot: LocalPortRadarSnapshot {
        store.localPortRadar
    }

    private var filteredEntries: [ListeningPortEntry] {
        let base = snapshot.filteredEntries(by: store.localPortRadarFilter)
        let trimmed = store.portRadarSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return base }
        return base.filter { entry in
            String(entry.port).contains(trimmed)
                || entry.processName.localizedCaseInsensitiveContains(trimmed)
                || entry.bindAddress.localizedCaseInsensitiveContains(trimmed)
                || (entry.serviceHint?.localizedCaseInsensitiveContains(trimmed) ?? false)
                || (entry.gitAttribution?.repoName.localizedCaseInsensitiveContains(trimmed) ?? false)
                || (entry.gitAttribution?.branchName?.localizedCaseInsensitiveContains(trimmed) ?? false)
                || (entry.gitAttribution?.worktreeName?.localizedCaseInsensitiveContains(trimmed) ?? false)
                || (entry.gitAttribution?.agentHint?.localizedCaseInsensitiveContains(trimmed) ?? false)
                || (entry.redactedWorkingDirectory?.localizedCaseInsensitiveContains(trimmed) ?? false)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                PageHeader(
                    title: "本地预览端口与项目分支",
                    subtitle: "查清“3000 / 5173 / 8080 端口被占用了”到底是哪个 AI 项目分支在跑预览网页，顺便看看有没有不小心对同 Wi-Fi 开放。",
                    eyebrow: "运行 · 进程与端口"
                ) {
                    HStack(spacing: 8) {
                        if store.localPortRadarIsScanning {
                            StaticBusyIndicator().controlSize(.small)
                        }
                        CNCeramicActionButton(
                            title: "刷新端口",
                            symbol: "arrow.clockwise",
                            disabled: store.localPortRadarIsScanning
                        ) {
                            Task { await store.refreshLocalPortRadar(force: true) }
                        }
                    }
                }

                telemetryRibbon

                if !snapshot.conflictGroups.isEmpty {
                    conflictBannerSection
                }

                if snapshot.lanExposedCount > 0 {
                    InlineBanner(
                        title: CNL10n.format("有 %d 个本地测试网页/服务正对同一 Wi-Fi 开放", snapshot.lanExposedCount),
                        detail: "以前让 AI 启动网站预览时开启了局域网可见（0.0.0.0），连在同一个咖啡馆或办公室 Wi-Fi 的别人也能打开这个测试端口。如果只是自己调试，不用时建议关掉。",
                        kind: .warning
                    )
                }

                filterAndSearchBar

                if snapshot.capturedAt == .distantPast && !store.localPortRadarIsScanning {
                    EmptyPanel(
                        symbol: "dot.radiowaves.left.and.right",
                        title: "还没查看过本机正在跑的预览端口",
                        detail: "无需任何特殊权限，一键列出当前正在后台运行的所有本地预览网页与服务端口。",
                        actionTitle: "立即查看"
                    ) {
                        Task { await store.refreshLocalPortRadar(force: true) }
                    }
                } else if filteredEntries.isEmpty && !store.localPortRadarIsScanning {
                    EmptyPanel(
                        symbol: "network.slash",
                        title: "当前没有匹配的预览端口",
                        detail: snapshot.entries.isEmpty
                            ? "你电脑上目前没有后台运行的测试网页或本地端口服务。"
                            : "可以清空搜索词或切回“全部端口”。",
                        actionTitle: snapshot.entries.isEmpty ? "重新刷新" : "显示全部端口"
                    ) {
                        if snapshot.entries.isEmpty {
                            Task { await store.refreshLocalPortRadar(force: true) }
                        } else {
                            store.portRadarSearchQuery = ""
                            store.localPortRadarFilter = .all
                        }
                    }
                } else {
                    portLedgerContainer
                }

                CNDetailSection(
                    title: "安心说明",
                    summary: "本页只帮你看清是谁占了端口，不会乱改网络设置或误关服务",
                    symbol: "lock.shield"
                ) {
                    Text("只读取你自己电脑上正在运行的本地端口与所属项目文件夹，不碰防火墙。如果想关掉某个不再需要的预览服务，点行尾按钮去进程页确认退出即可。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
            .padding(.horizontal, CNTheme.pagePadding)
            .padding(.top, 14)
            .padding(.bottom, 136)
        }
        .cnFloatingNavScrollMask()
        .onAppear {
            applyRequestedPortSearchIfNeeded()
        }
        .onChange(of: store.requestedPortRadarSearchQuery) { _, _ in
            applyRequestedPortSearchIfNeeded()
        }
    }

    private func applyRequestedPortSearchIfNeeded() {
        guard let requested = store.requestedPortRadarSearchQuery else { return }
        store.portRadarSearchQuery = requested
        store.localPortRadarFilter = .all
        store.requestedPortRadarSearchQuery = nil
    }

    private var telemetryRibbon: some View {
        CNTelemetryRibbon(cells: [
            CNTelemetryCellData(
                id: "all",
                label: "正在跑的端口",
                value: "\(snapshot.uniquePortCount)",
                detail: CNL10n.format("共 %d 个服务入口", snapshot.entries.count),
                statusDot: CNTheme.accent,
                isSelected: store.localPortRadarFilter == .all,
                action: { store.localPortRadarFilter = .all }
            ),
            CNTelemetryCellData(
                id: "dev",
                label: "常用网页预览口",
                value: "\(snapshot.commonDevPortCount)",
                detail: "如 3000 / 5173 / 8000 / 8080",
                symbol: "hammer",
                isSelected: store.localPortRadarFilter == .commonDevPorts,
                action: {
                    store.localPortRadarFilter = store.localPortRadarFilter == .commonDevPorts ? .all : .commonDevPorts
                }
            ),
            CNTelemetryCellData(
                id: "worktree",
                label: "AI 独立开发分支",
                value: "\(snapshot.gitWorktreeCount)",
                detail: "自动标出属于哪个项目分支",
                symbol: "arrow.triangle.branch",
                isSelected: store.localPortRadarFilter == .gitWorktrees,
                action: {
                    store.localPortRadarFilter = store.localPortRadarFilter == .gitWorktrees ? .all : .gitWorktrees
                }
            ),
            CNTelemetryCellData(
                id: "lan",
                label: "同 Wi-Fi 可见",
                value: "\(snapshot.lanExposedCount)",
                detail: snapshot.lanExposedCount == 0 ? "很安全，全部仅自己电脑可见" : "同 Wi-Fi 其他设备也能连",
                statusDot: snapshot.lanExposedCount == 0 ? CNTheme.success : CNTheme.warning,
                valueTint: snapshot.lanExposedCount == 0 ? nil : CNTheme.warning,
                isSelected: store.localPortRadarFilter == .lanExposed,
                action: {
                    store.localPortRadarFilter = store.localPortRadarFilter == .lanExposed ? .all : .lanExposed
                }
            )
        ])
    }

    private var conflictBannerSection: some View {
        SurfaceCard(
            title: "多进程共用端口提醒",
            symbol: "exclamationmark.triangle.fill",
            tint: CNTheme.warning
        ) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(snapshot.conflictGroups) { group in
                    HStack(alignment: .top, spacing: 10) {
                        Text(verbatim: ":\(group.port)")
                            .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(CNTheme.warning)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(CNTheme.warning.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.summary)
                                .font(.system(size: 12.5, weight: .medium))
                            Text(verbatim: group.entries.map { "\($0.processName) (PID \($0.pid) · \($0.displayAddress))" }.joined(separator: "  |  "))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
            }
        }
    }

    private var filterAndSearchBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                segmentedFilter
                Spacer(minLength: 10)
                searchField.frame(width: 260)
            }
            VStack(alignment: .leading, spacing: 8) {
                segmentedFilter
                searchField
            }
        }
    }

    private var segmentedFilter: some View {
        CNSegmentedFilterBar(
            items: [
                CNSegmentedFilterItem(id: LocalPortRadarFilter.all, title: CNL10n.string("全部监听"), badgeCount: snapshot.entries.count),
                CNSegmentedFilterItem(id: LocalPortRadarFilter.commonDevPorts, title: CNL10n.string("常用开发端口"), badgeCount: snapshot.commonDevPortCount),
                CNSegmentedFilterItem(id: LocalPortRadarFilter.gitWorktrees, title: CNL10n.string("Git Worktree"), badgeCount: snapshot.gitWorktreeCount),
                CNSegmentedFilterItem(id: LocalPortRadarFilter.lanExposed, title: CNL10n.string("局域网暴露"), badgeCount: snapshot.lanExposedCount, isAlert: snapshot.lanExposedCount > 0)
            ],
            selection: $store.localPortRadarFilter
        )
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("搜索端口、进程、仓库或分支…", text: $store.portRadarSearchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .accessibilityLabel(CNL10n.string("搜索监听端口与 Worktree"))
            if !store.portRadarSearchQuery.isEmpty {
                Button {
                    store.portRadarSearchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(CNL10n.string("清除搜索"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .cnLiquidGlassCapsule()
    }

    private var selectedPortEntry: ListeningPortEntry? {
        if let id = store.selectedPortRadarEntryID,
           let matched = filteredEntries.first(where: { $0.id == id }) {
            return matched
        }
        return filteredEntries.first
    }

    private func matchedProcessNode(for entry: ListeningPortEntry) -> AgentProcessNode? {
        store.agentProcessTopology.nodes.first { $0.pid == entry.pid }
    }

    /// Open warm-paper borderless port ledger with side-by-side linked process/host/branch inspector.
    private var portLedgerContainer: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 14) {
                portLedgerList
                    .frame(minWidth: 460, maxWidth: .infinity)
                if let entry = selectedPortEntry {
                    portInspectorPanel(entry)
                        .frame(width: 310)
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                portLedgerList
                if let entry = selectedPortEntry {
                    portInspectorPanel(entry)
                }
            }
        }
    }

    private var portLedgerList: some View {
        CNOpenPaperSection("当前监听端点") {
            Text(verbatim: "\(filteredEntries.count)")
                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
        } content: {
            LazyVStack(spacing: 0) {
                ForEach(Array(filteredEntries.enumerated()), id: \.element.id) { index, entry in
                    portRow(entry)
                    if index < filteredEntries.count - 1 {
                        Rectangle()
                            .fill(CNTheme.divider)
                            .frame(height: 0.65)
                            .padding(.leading, 82)
                    }
                }
            }
        }
    }

    private func portInspectorPanel(_ entry: ListeningPortEntry) -> some View {
        let matchedNode = matchedProcessNode(for: entry)
        return SurfaceCard(
            title: CNL10n.format("端口 :%d 归属与风险", entry.port),
            symbol: entry.isExposedToLAN ? "exclamationmark.triangle" : "point.3.connected.trianglepath.dotted",
            prominence: .quiet,
            tint: entry.isExposedToLAN ? CNTheme.warning : CNTheme.accent
        ) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.processName)
                        .font(.system(size: 14, weight: .semibold))
                    Text(verbatim: "PID \(entry.pid) · \(entry.displayAddress)")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    inspectorMetaRow(
                        label: "监听暴露",
                        value: entry.isExposedToLAN ? CNL10n.string("同 Wi-Fi 可见（0.0.0.0）") : CNL10n.string("仅本机回环")
                    )
                    if let git = entry.gitAttribution {
                        inspectorMetaRow(
                            label: "项目与分支",
                            value: [git.repoName, git.displayBranchLabel].compactMap { $0 }.joined(separator: " · ")
                        )
                        if let agent = git.agentHint {
                            inspectorMetaRow(label: "推断助手", value: agent)
                        }
                    }
                    if let matchedNode {
                        inspectorMetaRow(
                            label: "宿主归属",
                            value: matchedNode.anchorHostName ?? CNL10n.string("独立或已失去宿主")
                        )
                    } else {
                        inspectorMetaRow(
                            label: "宿主归属",
                            value: CNL10n.string("未归入 AI 孤儿候选（可定位系统进程组核对）")
                        )
                    }
                    if let dir = entry.gitAttribution?.redactedRootPath ?? entry.redactedWorkingDirectory {
                        inspectorMetaRow(label: "工作目录", value: dir)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 7) {
                    Button {
                        store.openPortProcessForTermination(entry)
                    } label: {
                        Label("查看所属进程", systemImage: "arrow.up.right.square")
                            .frame(maxWidth: .infinity)
                    }
                    .cnGlassButton(prominent: true)
                    .controlSize(.small)

                    HStack(spacing: 8) {
                        if let loopbackURL = entry.loopbackURLString {
                            Button {
                                copyLoopbackURL(loopbackURL, entryID: entry.id)
                            } label: {
                                Label(
                                    copiedEntryID == entry.id ? "已复制" : "复制地址",
                                    systemImage: copiedEntryID == entry.id ? "checkmark" : "doc.on.doc"
                                )
                            }
                            .cnGlassButton()
                            .controlSize(.small)
                        }

                        if let revealPath = entry.gitAttribution?.rootPath ?? entry.workingDirectory {
                            Button {
                                store.revealInFinder(URL(fileURLWithPath: revealPath))
                            } label: {
                                Label("访达定位", systemImage: "folder")
                            }
                            .cnGlassButton()
                            .controlSize(.small)
                        }
                    }
                }
            }
        }
    }

    private func inspectorMetaRow(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(CNL10n.string(label))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.system(size: 11.5))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func portRow(_ entry: ListeningPortEntry) -> some View {
        let isHovered = hoveredEntryID == entry.id
        let isSelected = selectedPortEntry?.id == entry.id
        return HStack(alignment: .center, spacing: 12) {
            // Column 1: Calibrated fixed-width port badge
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(verbatim: ":\(entry.port)")
                        .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(entry.isExposedToLAN ? CNTheme.warning : CNTheme.accent)
                    Text(entry.addressFamily.displayName)
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
            }
            .frame(width: 68)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                entry.isExposedToLAN ? CNTheme.warning.opacity(0.09) : CNTheme.surfaceSubtle,
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(
                        entry.isExposedToLAN ? CNTheme.warning.opacity(0.26) : CNTheme.hairline,
                        lineWidth: 0.65
                    )
            )

            // Column 2: Process identity, socket address, Git worktree & working directory
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(entry.processName)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(verbatim: "PID \(entry.pid)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text(entry.displayAddress)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    if let git = entry.gitAttribution {
                        HStack(spacing: 4) {
                            Image(systemName: git.isWorktree ? "arrow.triangle.branch" : "folder")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(git.isWorktree ? CNTheme.mint : CNTheme.cyan)
                            Text(git.repoName)
                                .font(.system(size: 10.5, weight: .medium))
                            if let branch = git.displayBranchLabel {
                                Text("·")
                                    .foregroundStyle(.tertiary)
                                Text(branch)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(CNTheme.surfaceSubtle, in: Capsule())
                        .overlay(Capsule().strokeBorder(CNTheme.hairline, lineWidth: 0.55))
                    }
                }

                HStack(spacing: 6) {
                    if let hint = entry.serviceHint {
                        Text(hint)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Text("·")
                            .font(.system(size: 10))
                            .foregroundStyle(.quaternary)
                    }
                    if let pathText = entry.gitAttribution?.redactedRootPath ?? entry.redactedWorkingDirectory {
                        Text(pathText)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }

            Spacer(minLength: 8)

            // Column 3: Exposure badge & compact single-row action cluster
            HStack(spacing: 6) {
                StatusPill(
                    text: entry.isExposedToLAN ? "局域网暴露" : "仅本机回环",
                    symbol: entry.isExposedToLAN ? "exclamationmark.triangle" : "lock.shield",
                    style: entry.isExposedToLAN ? .warning : .success
                )

                if let loopbackURL = entry.loopbackURLString {
                    Button {
                        copyLoopbackURL(loopbackURL, entryID: entry.id)
                    } label: {
                        Label(
                            copiedEntryID == entry.id ? "已复制" : "复制地址",
                            systemImage: copiedEntryID == entry.id ? "checkmark" : "doc.on.doc"
                        )
                        .font(.system(size: 11, weight: .medium))
                    }
                    .cnGlassButton()
                    .controlSize(.small)
                }

                if let revealPath = entry.gitAttribution?.rootPath ?? entry.workingDirectory {
                    Button {
                        store.revealInFinder(URL(fileURLWithPath: revealPath))
                    } label: {
                        Image(systemName: "folder")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .cnGlassButton()
                    .controlSize(.small)
                    .help("在 Finder 中打开所属目录或 Worktree")
                    .accessibilityLabel("Finder")
                }

                Button {
                    store.selectedPortRadarEntryID = entry.id
                    store.openPortProcessForTermination(entry)
                } label: {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 11, weight: .medium))
                }
                .cnGlassButton()
                .controlSize(.small)
                .help(CNL10n.string("查看所属进程"))
                .accessibilityLabel(CNL10n.string("查看所属进程"))

                Menu {
                    portRowMenuContent(entry)
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(CNL10n.string("更多操作"))
                .accessibilityLabel(CNL10n.string("更多操作"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            isSelected
                ? CNTheme.accent.opacity(0.09)
                : (isHovered ? CNTheme.rowHover : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            store.selectedPortRadarEntryID = entry.id
        }
        .onHover { hovering in
            hoveredEntryID = hovering ? entry.id : (hoveredEntryID == entry.id ? nil : hoveredEntryID)
        }
        .contextMenu {
            portRowMenuContent(entry)
        }
    }

    @ViewBuilder
    private func portRowMenuContent(_ entry: ListeningPortEntry) -> some View {
        if let loopbackURL = entry.loopbackURLString {
            Button(CNL10n.string("复制地址")) {
                copyLoopbackURL(loopbackURL, entryID: entry.id)
            }
        }
        if let revealPath = entry.gitAttribution?.rootPath ?? entry.workingDirectory {
            Button("在 Finder 中显示") {
                store.revealInFinder(URL(fileURLWithPath: revealPath))
            }
        }
        Divider()
        Button(CNL10n.string("查看所属进程")) {
            store.selectedPortRadarEntryID = entry.id
            store.openPortProcessForTermination(entry)
        }
    }

    private func copyLoopbackURL(_ urlString: String, entryID: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(urlString, forType: .string)
        copiedEntryID = entryID
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if copiedEntryID == entryID {
                copiedEntryID = nil
            }
        }
    }
}

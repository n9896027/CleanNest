import AppKit
import SwiftUI
import CleanNestCore

struct LocalPortRadarView: View {
    @EnvironmentObject private var store: AppStore
    @State private var searchQuery = ""
    @State private var copiedEntryID: String?
    @State private var hoveredEntryID: String?

    private var snapshot: LocalPortRadarSnapshot {
        store.localPortRadar
    }

    private var filteredEntries: [ListeningPortEntry] {
        let base = snapshot.filteredEntries(by: store.localPortRadarFilter)
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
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
                    title: "端口与 Worktree",
                    subtitle: "纯原生 Darwin 监听端口雷达，反向映射进程工作目录、Git Worktree 与局域网暴露风险。",
                    eyebrow: "运行控制 · 零子进程探针"
                ) {
                    HStack(spacing: 8) {
                        if store.localPortRadarIsScanning {
                            ProgressView().controlSize(.small)
                        }
                        Button {
                            Task { await store.refreshLocalPortRadar(force: true) }
                        } label: {
                            Label("刷新端口", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(store.localPortRadarIsScanning)
                    }
                }

                telemetryRibbon

                if !snapshot.conflictGroups.isEmpty {
                    conflictBannerSection
                }

                if snapshot.lanExposedCount > 0 {
                    InlineBanner(
                        title: CNL10n.format("发现 %d 个非回环监听端点", snapshot.lanExposedCount),
                        detail: "这些服务绑定了 0.0.0.0、:: 或指定网卡地址，可能可从同一局域网访问。CleanNest 保持只读，不会修改防火墙。",
                        kind: .warning
                    )
                }

                filterAndSearchBar

                if snapshot.capturedAt == .distantPast && !store.localPortRadarIsScanning {
                    EmptyPanel(
                        symbol: "dot.radiowaves.left.and.right",
                        title: "尚未扫描本机监听端口",
                        detail: "直接通过内核文件描述符读取当前用户进程的 TCP LISTEN 端口，不依赖 lsof 或管理员权限。",
                        actionTitle: "立即扫描"
                    ) {
                        Task { await store.refreshLocalPortRadar(force: true) }
                    }
                } else if filteredEntries.isEmpty && !store.localPortRadarIsScanning {
                    EmptyPanel(
                        symbol: "network.slash",
                        title: "当前筛选条件下没有监听端口",
                        detail: snapshot.entries.isEmpty
                            ? "当前用户进程没有处于 TCP LISTEN 状态的端口。"
                            : "可以清空搜索关键词或切换回“全部监听”。",
                        actionTitle: snapshot.entries.isEmpty ? "重新扫描" : "显示全部监听"
                    ) {
                        if snapshot.entries.isEmpty {
                            Task { await store.refreshLocalPortRadar(force: true) }
                        } else {
                            searchQuery = ""
                            store.localPortRadarFilter = .all
                        }
                    }
                } else {
                    portLedgerContainer
                }

                CNDetailSection(
                    title: "操作安全边界",
                    summary: "端口列表保持只读；终止进程统一跳转受保护确认流",
                    symbol: "lock.shield"
                ) {
                    Text("端口雷达仅读取当前用户进程的监听 Socket 与工作目录，不发送网络包、不扫描局域网其他设备。为防止误杀服务，此处不提供一键强杀，需点击行尾按钮前往「系统状态 → 内存进程」二次确认退出。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
            .padding(CNTheme.pagePadding)
        }
    }

    private var telemetryRibbon: some View {
        CNTelemetryRibbon(cells: [
            CNTelemetryCellData(
                id: "all",
                label: "监听端口",
                value: "\(snapshot.uniquePortCount)",
                detail: CNL10n.format("共 %d 条监听端点", snapshot.entries.count),
                statusDot: CNTheme.accent,
                isSelected: store.localPortRadarFilter == .all,
                action: { store.localPortRadarFilter = .all }
            ),
            CNTelemetryCellData(
                id: "dev",
                label: "常用开发端口",
                value: "\(snapshot.commonDevPortCount)",
                detail: "3000 / 5173 / 8000 / 8080 / 11434 等",
                symbol: "hammer",
                isSelected: store.localPortRadarFilter == .commonDevPorts,
                action: {
                    store.localPortRadarFilter = store.localPortRadarFilter == .commonDevPorts ? .all : .commonDevPorts
                }
            ),
            CNTelemetryCellData(
                id: "worktree",
                label: "Git Worktree",
                value: "\(snapshot.gitWorktreeCount)",
                detail: "已反向归属到 Worktree 分支",
                symbol: "arrow.triangle.branch",
                isSelected: store.localPortRadarFilter == .gitWorktrees,
                action: {
                    store.localPortRadarFilter = store.localPortRadarFilter == .gitWorktrees ? .all : .gitWorktrees
                }
            ),
            CNTelemetryCellData(
                id: "lan",
                label: "局域网暴露",
                value: "\(snapshot.lanExposedCount)",
                detail: snapshot.lanExposedCount == 0 ? "全部仅限本机回环" : "绑定 0.0.0.0 / :: 或网卡",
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
            TextField("搜索端口、进程、仓库或分支…", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .accessibilityLabel(CNL10n.string("搜索监听端口与 Worktree"))
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7.5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                .strokeBorder(CNTheme.hairline, lineWidth: 0.65)
        )
    }

    /// Seamless tabular ledger container for high-density port scanning.
    private var portLedgerContainer: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "list.bullet.rectangle")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(CNL10n.string("当前监听端点"))
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(verbatim: "\(filteredEntries.count)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(CNTheme.surfaceSubtle, in: Capsule())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Rectangle().fill(CNTheme.divider).frame(height: 0.75)

            LazyVStack(spacing: 0) {
                ForEach(Array(filteredEntries.enumerated()), id: \.element.id) { index, entry in
                    portRow(entry)
                    if index < filteredEntries.count - 1 {
                        Rectangle()
                            .fill(CNTheme.divider)
                            .frame(height: 0.75)
                            .padding(.leading, 94)
                    }
                }
            }
        }
        .background(CNTheme.surface, in: RoundedRectangle(cornerRadius: CNTheme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: CNTheme.cardRadius, style: .continuous)
                .strokeBorder(CNTheme.hairline, lineWidth: 0.75)
        )
    }

    private func portRow(_ entry: ListeningPortEntry) -> some View {
        let isHovered = hoveredEntryID == entry.id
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
                                .foregroundStyle(git.isWorktree ? CNTheme.violet : CNTheme.cyan)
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
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if let revealPath = entry.gitAttribution?.rootPath ?? entry.workingDirectory {
                    Button {
                        store.revealInFinder(URL(fileURLWithPath: revealPath))
                    } label: {
                        Image(systemName: "folder")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("在 Finder 中打开所属目录或 Worktree")
                    .accessibilityLabel("Finder")
                }

                Button {
                    store.openPortProcessForTermination(entry)
                } label: {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(CNL10n.string("进程退出确认…"))
                .accessibilityLabel(CNL10n.string("进程退出确认…"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(isHovered ? CNTheme.rowHover : Color.clear)
        .contentShape(Rectangle())
        .onHover { hovering in
            hoveredEntryID = hovering ? entry.id : (hoveredEntryID == entry.id ? nil : hoveredEntryID)
        }
        .contextMenu {
            if let loopbackURL = entry.loopbackURLString {
                Button(CNL10n.string("复制地址")) {
                    copyLoopbackURL(loopbackURL, entryID: entry.id)
                }
            }
            if let revealPath = entry.gitAttribution?.rootPath ?? entry.workingDirectory {
                Button("Finder") {
                    store.revealInFinder(URL(fileURLWithPath: revealPath))
                }
            }
            Divider()
            Button(CNL10n.string("进程退出确认…")) {
                store.openPortProcessForTermination(entry)
            }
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

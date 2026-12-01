import AppKit
import SwiftUI
import CleanNestCore

struct LocalPortRadarView: View {
    @EnvironmentObject private var store: AppStore
    @State private var searchQuery = ""
    @State private var copiedEntryID: String?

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
            VStack(alignment: .leading, spacing: 18) {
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

                summaryMetrics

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
                    portListCard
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

    private var summaryMetrics: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { summaryMetricCards }
            VStack(spacing: 10) { summaryMetricCards }
        }
    }

    @ViewBuilder
    private var summaryMetricCards: some View {
        MetricCard(
            label: "监听端口",
            value: "\(snapshot.uniquePortCount)",
            detail: CNL10n.format("共 %d 条监听端点", snapshot.entries.count),
            symbol: "dot.radiowaves.left.and.right",
            tint: CNTheme.accent
        )
        MetricCard(
            label: "常用开发端口",
            value: "\(snapshot.commonDevPortCount)",
            detail: "3000 / 5173 / 8000 / 8080 / 11434 等",
            symbol: "hammer",
            tint: CNTheme.cyan
        )
        MetricCard(
            label: "Git Worktree",
            value: "\(snapshot.gitWorktreeCount)",
            detail: "已反向归属到 Worktree 分支",
            symbol: "arrow.triangle.branch",
            tint: CNTheme.violet
        )
        MetricCard(
            label: "局域网暴露",
            value: "\(snapshot.lanExposedCount)",
            detail: snapshot.lanExposedCount == 0 ? "全部仅限本机回环" : "绑定 0.0.0.0 / :: 或网卡",
            symbol: "network",
            tint: snapshot.lanExposedCount == 0 ? CNTheme.success : CNTheme.warning
        )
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
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(CNTheme.warning)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(CNTheme.warning.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(group.summary)
                                .font(.subheadline.weight(.medium))
                            Text(verbatim: group.entries.map { "\($0.processName) (PID \($0.pid) · \($0.displayAddress))" }.joined(separator: "  |  "))
                                .font(.caption.monospaced())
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
                filterChips
                Spacer(minLength: 10)
                searchField.frame(width: 240)
            }
            VStack(alignment: .leading, spacing: 10) {
                filterChips
                searchField
            }
        }
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(LocalPortRadarFilter.allCases) { filter in
                    let isSelected = store.localPortRadarFilter == filter
                    Button {
                        store.localPortRadarFilter = filter
                    } label: {
                        Text(filterLabel(filter))
                            .font(.caption.weight(isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? CNTheme.accent : .secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                isSelected ? CNTheme.accent.opacity(0.14) : CNTheme.surfaceSubtle.opacity(0.65),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(isSelected ? CNL10n.string("已选中") : "")
                }
            }
        }
    }

    private func filterLabel(_ filter: LocalPortRadarFilter) -> String {
        switch filter {
        case .all:
            return CNL10n.format("全部监听（%d）", snapshot.entries.count)
        case .commonDevPorts:
            return CNL10n.format("常用开发端口（%d）", snapshot.commonDevPortCount)
        case .gitWorktrees:
            return CNL10n.format("Git Worktree 进程（%d）", snapshot.gitWorktreeCount)
        case .lanExposed:
            return CNL10n.format("局域网暴露端口（%d）", snapshot.lanExposedCount)
        }
    }

    private var searchField: some View {
        TextField("搜索端口、进程、仓库或分支…", text: $searchQuery)
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)
            .accessibilityLabel(CNL10n.string("搜索监听端口与 Worktree"))
    }

    private var portListCard: some View {
        SurfaceCard(
            title: "当前监听端点",
            symbol: "list.bullet.rectangle",
            tint: CNTheme.accent
        ) {
            LazyVStack(spacing: 0) {
                ForEach(Array(filteredEntries.enumerated()), id: \.element.id) { index, entry in
                    portRow(entry)
                    if index < filteredEntries.count - 1 {
                        Divider().padding(.vertical, 6)
                    }
                }
            }
        }
    }

    private func portRow(_ entry: ListeningPortEntry) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .center, spacing: 3) {
                Text(verbatim: ":\(entry.port)")
                    .font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(entry.isExposedToLAN ? CNTheme.warning : CNTheme.accent)
                Text(entry.addressFamily.displayName)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.tertiary)
            }
            .frame(width: 68)
            .padding(.vertical, 7)
            .background(
                (entry.isExposedToLAN ? CNTheme.warning : CNTheme.accent).opacity(0.11),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(entry.processName)
                        .font(.subheadline.weight(.semibold))
                    Text(verbatim: "PID \(entry.pid)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Text(entry.displayAddress)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    StatusPill(
                        text: entry.isExposedToLAN ? "局域网暴露" : "仅本机回环",
                        symbol: entry.isExposedToLAN ? "exclamationmark.triangle" : "lock.shield",
                        style: entry.isExposedToLAN ? .warning : .success
                    )
                }

                if let hint = entry.serviceHint {
                    Text(hint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let git = entry.gitAttribution {
                    HStack(spacing: 6) {
                        Image(systemName: git.isWorktree ? "arrow.triangle.branch" : "folder")
                            .font(.caption2)
                            .foregroundStyle(git.isWorktree ? CNTheme.violet : CNTheme.cyan)
                        Text(git.repoName)
                            .font(.caption.weight(.semibold))
                        if git.isWorktree, let worktreeName = git.worktreeName {
                            Text(worktreeName)
                                .font(.caption2.monospaced())
                                .foregroundStyle(CNTheme.violet)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(CNTheme.violet.opacity(0.12), in: Capsule())
                        }
                        if let branch = git.displayBranchLabel {
                            Text(branch)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(CNTheme.surfaceSubtle, in: Capsule())
                        }
                        if let agentHint = git.agentHint {
                            Text(agentHint)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(CNTheme.accent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(CNTheme.accent.opacity(0.12), in: Capsule())
                        }
                    }
                    Text(git.redactedRootPath)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else if let cwd = entry.redactedWorkingDirectory {
                    Text(cwd)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 6) {
                    if let loopbackURL = entry.loopbackURLString {
                        Button {
                            copyLoopbackURL(loopbackURL, entryID: entry.id)
                        } label: {
                            Label(
                                copiedEntryID == entry.id ? "已复制" : "复制地址",
                                systemImage: copiedEntryID == entry.id ? "checkmark" : "doc.on.doc"
                            )
                        }
                        .controlSize(.small)
                    }

                    if let revealPath = entry.gitAttribution?.rootPath ?? entry.workingDirectory {
                        Button {
                            store.revealInFinder(URL(fileURLWithPath: revealPath))
                        } label: {
                            Label("Finder", systemImage: "folder")
                        }
                        .controlSize(.small)
                        .help("在 Finder 中打开所属目录或 Worktree")
                    }
                }

                Button {
                    store.openPortProcessForTermination(entry)
                } label: {
                    Label("进程退出确认…", systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 5)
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

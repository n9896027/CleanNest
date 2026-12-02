import SwiftUI
import CleanNestCore
import CleanNestMutation

struct RuntimeProcessTreeView: View {
    private enum DispositionFilter: String, CaseIterable, Identifiable {
        case all = "全部进程"
        case orphaned = "孤儿候选"
        case active = "活跃挂载"
        case managed = "受管守护"

        var id: String { rawValue }
    }

    @EnvironmentObject private var store: AppStore
    @State private var filter: DispositionFilter = .all
    @State private var showingReapConfirmation = false
    @State private var showingForceKillConfirmation = false

    private var snapshot: AgentProcessTopologySnapshot {
        store.agentProcessTopology
    }

    private var orphanedNodes: [AgentProcessNode] {
        snapshot.orphanedCandidates
    }

    private var activeGroups: [AgentProcessTopologyGroup] {
        snapshot.hostGroups.filter { $0.disposition == .activeAttached }
    }

    private var ungroupedActiveNodes: [AgentProcessNode] {
        let groupedIDs = Set(activeGroups.flatMap { $0.nodes.map(\.id) })
        return snapshot.activeAttachedNodes.filter { !groupedIDs.contains($0.id) }
    }

    private var managedNodes: [AgentProcessNode] {
        snapshot.managedServiceNodes
    }

    private var selectedNodes: [AgentProcessNode] {
        store.selectedOrphanProcessNodes
    }

    private var selectedBytes: Int64 {
        selectedNodes.reduce(0) { $0 + max(0, $1.physicalFootprintBytes) }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    PageHeader(
                        title: "孤儿与进程树",
                        subtitle: "区分活跃宿主挂载、受管守护与残留孤儿 MCP / 无头浏览器，全程四元组复核。",
                        eyebrow: "运行控制 · 拓扑治理"
                    ) {
                        HStack(spacing: 8) {
                            if store.agentProcessTopologyIsScanning {
                                ProgressView().controlSize(.small)
                            }
                            Button {
                                Task { await store.refreshAgentProcessTopology(force: true) }
                            } label: {
                                Label("重新扫描", systemImage: "arrow.clockwise")
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(store.agentProcessTopologyIsScanning || store.orphanProcessReapIsRunning)
                        }
                    }

                    telemetryRibbon

                    if let message = store.orphanProcessReapMessage {
                        InlineBanner(
                            title: store.orphanProcessReapMessageIsWarning ? "回收需要留意" : "回收已完成",
                            detail: message,
                            kind: store.orphanProcessReapMessageIsWarning ? .warning : .success,
                            actionTitle: store.pendingForceKillOrphanNodes.isEmpty ? nil : "二次确认强杀…"
                        ) {
                            showingForceKillConfirmation = true
                        }
                    }

                    if !snapshot.launchAgentQuerySucceeded {
                        InlineBanner(
                            title: "LaunchAgents 清单读取受限",
                            detail: "为防止误杀常驻守护进程，本次未完整读取用户 LaunchAgents 列表，回收候选已自动收紧。",
                            kind: .warning
                        )
                    }

                    filterBar

                    if snapshot.capturedAt == .distantPast && !store.agentProcessTopologyIsScanning {
                        EmptyPanel(
                            symbol: "point.3.connected.trianglepath.dotted",
                            title: "尚未扫描 Agent 与 MCP 进程树",
                            detail: "仅按需扫描当前用户的 AI 宿主、MCP Server、子代理与无头浏览器进程；平时零后台轮询。",
                            actionTitle: "立即扫描"
                        ) {
                            Task { await store.refreshAgentProcessTopology(force: true) }
                        }
                    } else if snapshot.nodes.isEmpty && !store.agentProcessTopologyIsScanning {
                        EmptyPanel(
                            symbol: "checkmark.shield",
                            title: "未发现 AI / MCP 相关后台进程",
                            detail: snapshot.diagnostic,
                            actionTitle: "再次扫描"
                        ) {
                            Task { await store.refreshAgentProcessTopology(force: true) }
                        }
                    } else {
                        if filter == .all && orphanedNodes.isEmpty {
                            calmNoOrphanStrip
                        } else if filter == .all || filter == .orphaned {
                            orphanedSection
                        }

                        if filter == .all || filter == .active {
                            activeAttachedSection
                        }
                        if (filter == .all && !managedNodes.isEmpty) || filter == .managed {
                            managedServicesSection
                        }
                    }

                    CNDetailSection(
                        title: "三态判定与零泄密规则",
                        summary: "默认全不勾选；仅回收同时满足 5 项条件的孤儿候选",
                        symbol: "lock.shield"
                    ) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("1. 活跃挂载：祖先链中存在存活 AI 宿主或交互式终端会话，锁定禁止勾选。")
                            Text("2. 受管守护：由用户 LaunchAgents 托管的常驻服务（如 Ollama、oMLX），只读展示并引导至守护管理。")
                            Text("3. 孤儿候选：需同时满足 ppid=1、无控制终端、非 LaunchAgent 守护、命中 MCP/Agent/无头浏览器特征且孤立至少 15 分钟。")
                            Text("4. 零泄密边界：命令行参数仅用于内存态分类，含 KEY/TOKEN/SECRET/URL 凭据与用户主目录路径均在入模前脱敏。")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
                .padding(CNTheme.pagePadding)
            }

            if !orphanedNodes.isEmpty {
                orphanActionBar
            }
        }
        .sheet(isPresented: $showingReapConfirmation) {
            OrphanReapConfirmationSheet(
                preview: store.orphanProcessReapPreview,
                isRunning: store.orphanProcessReapIsRunning
            ) {
                showingReapConfirmation = false
                Task { await store.reapSelectedOrphanProcesses(allowForceKill: false) }
            }
        }
        .confirmationDialog(
            "对未响应进程执行超时强制结束（SIGKILL）？",
            isPresented: $showingForceKillConfirmation,
            titleVisibility: .visible
        ) {
            Button("确认强制结束", role: .destructive) {
                Task { await store.forceKillPendingOrphanProcesses() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(CNL10n.format(
                "将再次核对 %d 个进程的四元组身份与孤儿条件后发送 SIGKILL；未保存状态可能丢失，但不会影响活跃宿主。",
                store.pendingForceKillOrphanNodes.count
            ))
        }
    }

    private var telemetryRibbon: some View {
        CNTelemetryRibbon(cells: [
            CNTelemetryCellData(
                id: "orphaned",
                label: "孤儿候选",
                value: "\(orphanedNodes.count)",
                detail: orphanedNodes.isEmpty
                    ? "当前无孤儿进程"
                    : CNL10n.format("可回收约 %@", CleanNestFormatting.memoryBytes(snapshot.reclaimableOrphanBytes)),
                statusDot: orphanedNodes.isEmpty ? CNTheme.success : CNTheme.warning,
                valueTint: orphanedNodes.isEmpty ? nil : CNTheme.warning,
                isSelected: filter == .orphaned,
                action: { filter = filter == .orphaned ? .all : .orphaned }
            ),
            CNTelemetryCellData(
                id: "active",
                label: "活跃挂载",
                value: "\(snapshot.activeAttachedNodes.count)",
                detail: CNL10n.format("%d 个活跃宿主分组（锁定保护）", activeGroups.count),
                statusDot: CNTheme.accent,
                isSelected: filter == .active,
                action: { filter = filter == .active ? .all : .active }
            ),
            CNTelemetryCellData(
                id: "managed",
                label: "受管守护",
                value: "\(managedNodes.count)",
                detail: "由 launchd 托管，不作孤儿回收",
                symbol: "gearshape.2",
                isSelected: filter == .managed,
                action: { filter = filter == .managed ? .all : .managed }
            ),
            CNTelemetryCellData(
                id: "total",
                label: "扫描覆盖",
                value: "\(snapshot.totalScannedProcessCount)",
                detail: CleanNestFormatting.memoryBytes(snapshot.totalPhysicalFootprintBytes),
                symbol: "cpu",
                isSelected: filter == .all,
                action: { filter = .all }
            )
        ])
    }

    private var filterBar: some View {
        HStack {
            CNSegmentedFilterBar(
                items: [
                    CNSegmentedFilterItem(id: DispositionFilter.all, title: CNL10n.string("全部进程"), badgeCount: snapshot.nodes.count),
                    CNSegmentedFilterItem(id: DispositionFilter.orphaned, title: CNL10n.string("孤儿候选"), badgeCount: orphanedNodes.count, isAlert: !orphanedNodes.isEmpty),
                    CNSegmentedFilterItem(id: DispositionFilter.active, title: CNL10n.string("活跃挂载"), badgeCount: snapshot.activeAttachedNodes.count),
                    CNSegmentedFilterItem(id: DispositionFilter.managed, title: CNL10n.string("受管守护"), badgeCount: managedNodes.count)
                ],
                selection: $filter
            )
            Spacer()
        }
    }

    private var calmNoOrphanStrip: some View {
        HStack(spacing: 9) {
            Circle()
                .fill(CNTheme.success)
                .frame(width: 6, height: 6)
            Text(CNL10n.string("没有需要回收的孤儿进程"))
                .font(.system(size: 12, weight: .semibold))
            Text("·")
                .foregroundStyle(.tertiary)
            Text(CNL10n.string("所有正在运行的 MCP Server、子代理与无头浏览器均处于活跃挂载或受管守护状态。"))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .background(CNTheme.surface, in: RoundedRectangle(cornerRadius: 9.5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                .strokeBorder(CNTheme.hairline, lineWidth: 0.7)
        )
    }

    private var orphanedSection: some View {
        SurfaceCard(
            title: "孤儿候选（默认不勾选）",
            symbol: "exclamationmark.triangle.fill",
            prominence: orphanedNodes.isEmpty ? .quiet : .prominent,
            tint: orphanedNodes.isEmpty ? CNTheme.success : CNTheme.warning
        ) {
            if orphanedNodes.isEmpty {
                InlineBanner(
                    title: "没有需要回收的孤儿进程",
                    detail: "所有正在运行的 MCP Server、子代理与无头浏览器均处于活跃挂载或受管守护状态。",
                    kind: .success
                )
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 10) {
                        Text("仅勾选你确认不再需要的残留进程；回收前会逐一核对四元组与 ppid=1。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("全选可回收") { store.selectAllReapableOrphans() }
                            .controlSize(.small)
                            .disabled(store.orphanProcessReapIsRunning)
                        if !store.selectedOrphanProcessIDs.isEmpty {
                            Button("清空选择") { store.clearOrphanProcessSelection() }
                                .controlSize(.small)
                                .disabled(store.orphanProcessReapIsRunning)
                        }
                    }
                    .padding(.bottom, 10)

                    Rectangle().fill(CNTheme.divider).frame(height: 0.75)

                    ForEach(Array(orphanedNodes.enumerated()), id: \.element.id) { index, node in
                        orphanRow(node)
                        if index < orphanedNodes.count - 1 {
                            Rectangle().fill(CNTheme.divider).frame(height: 0.75).padding(.leading, 30)
                        }
                    }
                }
            }
        }
    }

    private func orphanRow(_ node: AgentProcessNode) -> some View {
        let isSelected = store.selectedOrphanProcessIDs.contains(node.id)
        return HStack(alignment: .top, spacing: 10) {
            Button {
                store.toggleOrphanProcessSelection(node)
            } label: {
                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                    .font(.system(size: 15))
                    .foregroundStyle(node.isReapableOrphan ? (isSelected ? CNTheme.warning : .secondary) : Color.secondary.opacity(0.4))
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .disabled(!node.isReapableOrphan || store.orphanProcessReapIsRunning)
            .accessibilityLabel(CNL10n.format("选择孤儿进程 %@", node.displayName))
            .accessibilityValue(CNL10n.string(isSelected ? "已选中" : "未选中"))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(node.displayName)
                        .font(.system(size: 13, weight: .semibold))
                    StatusPill(text: node.role.displayName, symbol: nil, style: .warning)
                    Text(verbatim: "PID \(node.pid)")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                    if !node.isReapableOrphan {
                        StatusPill(text: "受保护", symbol: "lock.fill", style: .neutral)
                    }
                }
                if !node.redactedCommandSummary.isEmpty {
                    Text(node.redactedCommandSummary)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Text(node.reason)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 10)

            VStack(alignment: .trailing, spacing: 2) {
                Text(node.formattedMemory)
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                Text(CNL10n.format("已运行 %@", node.formattedAge))
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(.tertiary)
                if let cpu = node.cpuPercent {
                    Text(String(format: "CPU %.1f%%", cpu))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.vertical, 9)
    }

    private var activeAttachedSection: some View {
        SurfaceCard(
            title: "活跃挂载（锁定保护）",
            symbol: "link",
            tint: CNTheme.accent
        ) {
            if activeGroups.isEmpty && ungroupedActiveNodes.isEmpty {
                Text("当前未检测到活跃挂载的 Agent 宿主或子进程。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(activeGroups.enumerated()), id: \.element.id) { index, group in
                        hostGroupLedgerRow(group)
                        if index < activeGroups.count - 1 || !ungroupedActiveNodes.isEmpty {
                            Rectangle()
                                .fill(CNTheme.divider)
                                .frame(height: 0.75)
                                .padding(.vertical, 10)
                        }
                    }

                    if !ungroupedActiveNodes.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(ungroupedActiveNodes) { node in
                                attachedNodeRow(node)
                            }
                        }
                    }
                }
            }
        }
    }

    private func hostGroupLedgerRow(_ group: AgentProcessTopologyGroup) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .center, spacing: 9) {
                Image(systemName: "terminal")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(CNTheme.accent)
                    .frame(width: 22, height: 22)
                    .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                            .strokeBorder(CNTheme.hairline, lineWidth: 0.6)
                    )

                Text(group.title)
                    .font(.system(size: 13, weight: .semibold))

                if let hostPID = group.hostPID {
                    Text(CNL10n.format("宿主 PID %@ · %d 个进程", String(hostPID), group.nodes.count))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                Text(CleanNestFormatting.memoryBytes(group.totalPhysicalFootprintBytes))
                    .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.primary)

                StatusPill(text: "锁定保护", symbol: "lock.fill", style: .success)
            }

            HStack(alignment: .top, spacing: 10) {
                Rectangle()
                    .fill(CNTheme.divider)
                    .frame(width: 1.5)
                    .padding(.leading, 10)
                    .padding(.vertical, 2)

                VStack(alignment: .leading, spacing: 5) {
                    ForEach(group.nodes) { node in
                        attachedNodeRow(node)
                    }
                }
            }
        }
    }

    private func attachedNodeRow(_ node: AgentProcessNode) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(node.role == .agentHost ? CNTheme.accent : Color.secondary.opacity(0.45))
                .frame(width: 5, height: 5)
                .padding(.top, 5)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(node.displayName)
                        .font(.system(size: 12, weight: .medium))
                    Text(CNL10n.string(node.role.displayName))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    Text(verbatim: "PID \(node.pid)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                if !node.ancestorChain.isEmpty {
                    let chain = node.ancestorChain.map(\.name).joined(separator: " → ")
                    Text(CNL10n.format("挂载链：%@", chain))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if !node.redactedCommandSummary.isEmpty {
                    Text(node.redactedCommandSummary)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 8)
            Text(node.formattedMemory)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private var managedServicesSection: some View {
        SurfaceCard(
            title: "受管守护（只读）",
            symbol: "gearshape.2",
            tint: CNTheme.accent
        ) {
            if managedNodes.isEmpty {
                Text("当前未检测到由 LaunchAgent 托管的 AI / MCP 守护进程。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(managedNodes.enumerated()), id: \.element.id) { index, node in
                        HStack(alignment: .center, spacing: 10) {
                            CNIconTile(symbol: "shield.lefthalf.filled", tint: CNTheme.accent, size: 26)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 7) {
                                    Text(node.displayName)
                                        .font(.system(size: 13, weight: .semibold))
                                    Text(verbatim: "PID \(node.pid)")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                    if let label = node.launchAgentLabel {
                                        Text(label)
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1.5)
                                            .background(CNTheme.surfaceSubtle, in: Capsule())
                                    }
                                }
                                Text(node.reason)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 10)
                            Text(node.formattedMemory)
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                            HStack(spacing: 6) {
                                Button("本地模型") { store.selection = .models }
                                    .controlSize(.small)
                                Button("启动项审计") { store.selection = .devDoctor }
                                    .controlSize(.small)
                            }
                        }
                        .padding(.vertical, 8)
                        if index < managedNodes.count - 1 {
                            Rectangle().fill(CNTheme.divider).frame(height: 0.75)
                        }
                    }
                }
            }
        }
    }

    private var orphanActionBar: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(CNL10n.format("已选 %d 个孤儿进程", selectedNodes.count))
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                Text(CNL10n.format(
                    "预计释放约 %@ · 先发 SIGTERM 优雅退出，绝不静默强杀",
                    CleanNestFormatting.memoryBytes(selectedBytes)
                ))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }
            Spacer()
            Button("回收选中孤儿进程…") {
                showingReapConfirmation = true
            }
            .buttonStyle(.borderedProminent)
            .tint(CNTheme.warning)
            .disabled(selectedNodes.isEmpty || store.orphanProcessReapIsRunning)
        }
        .padding(.horizontal, CNTheme.pagePadding)
        .padding(.vertical, 11)
        .background(CNTheme.surfaceElevated)
        .overlay(alignment: .top) {
            Rectangle().fill(CNTheme.hairline).frame(height: 0.75)
        }
    }
}

private struct OrphanReapConfirmationSheet: View {
    @Environment(\.dismiss) private var dismiss
    let preview: OrphanProcessReapPreview
    let isRunning: Bool
    let onConfirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("确认回收孤儿进程")
                        .font(.title3.weight(.semibold))
                    Text("执行前会逐个复核 (PID, 启动时间, UID, 可执行路径) 四元组且确认 ppid=1 仍成立。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            InlineBanner(
                title: "优雅终止优先（SIGTERM）",
                detail: "发送 SIGTERM 后等待 1.5 秒复查退出状态；不会自动发送 SIGKILL。所有结果将写入活动审计记录。",
                kind: .info
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(preview.items) { item in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: item.isEligible ? "checkmark.circle.fill" : "xmark.shield.fill")
                                .foregroundStyle(item.isEligible ? CNTheme.warning : CNTheme.danger)
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 8) {
                                    Text(item.node.displayName)
                                        .font(.system(size: 13, weight: .semibold))
                                    Text(verbatim: "PID \(item.node.pid)")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    Text(item.node.formattedMemory)
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    Text(CNL10n.format("孤立 %@", item.node.formattedAge))
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                Text(item.refusalReason ?? item.node.terminationImpact)
                                    .font(.caption)
                                    .foregroundStyle(item.isEligible ? .secondary : CNTheme.danger)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                        }
                        .padding(10)
                        .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 9))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9)
                                .strokeBorder(CNTheme.hairline, lineWidth: 0.6)
                        )
                    }
                }
            }

            HStack {
                Text(CNL10n.format(
                    "可回收 %d 项（预计释放 %@）",
                    preview.eligibleCount,
                    preview.formattedEstimatedMemory
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                Spacer()
                Button("取消") { dismiss() }
                Button("确认发送 SIGTERM") {
                    onConfirm()
                }
                .buttonStyle(.borderedProminent)
                .tint(CNTheme.warning)
                .disabled(preview.eligibleCount == 0 || isRunning)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 620, height: 460)
    }
}

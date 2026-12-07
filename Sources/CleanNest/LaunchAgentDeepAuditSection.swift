import SwiftUI
import CleanNestCore

/// Embedded read-only deep audit subsection inside MacDevDoctorView's LaunchAgents card.
/// Strictly follows Dev Guide §4.3–§4.7:
/// - Four segmented filters (`CNSegmentedFilterBar` with left/right arrow keyboard support)
/// - Dual icon+text evidence badges (`已确认` / `需要你确认`)
/// - Zero cleanup/delete/uninstall controls on any `.uncertain` row in view code
/// - Real NSPasteboard copy with 2-second inline receipt (Reduce Motion respected)
struct LaunchAgentDeepAuditSection: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let report: LaunchAgentDeepAuditReport

    @State private var selectedKind: LaunchAgentDeepFindingKind = .danglingScheduledJob
    @State private var expandedFindingIDs: Set<String> = []
    @State private var copiedFindingID: String?
    @State private var copyResetTask: Task<Void, Never>?

    private var verifiedCount: Int {
        report.findings.filter { $0.evidence == .verified }.count
    }

    private var uncertainCount: Int {
        report.findings.filter { $0.evidence == .uncertain }.count
    }

    private func count(for kind: LaunchAgentDeepFindingKind) -> Int {
        report.findings.filter { $0.kind == kind }.count
    }

    private var filteredFindings: [LaunchAgentDeepFinding] {
        report.findings.filter { $0.kind == selectedKind }
    }

    private var summarySentence: String {
        if report.findings.isEmpty {
            return CNL10n.string("没有发现需要处理的项目")
        }
        return CNL10n.format(
            "发现 %1$@ 项已确认问题，另有 %2$@ 项需要你确认",
            String(describing: verifiedCount),
            String(describing: uncertainCount)
        )
    }

    var body: some View {
        CNOpenPaperSection("深度体检") {
            Text(summarySentence)
                .font(.system(size: 11.5))
                .foregroundStyle(verifiedCount > 0 ? CNTheme.warning : .secondary)
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                if !report.launchctlAvailable {
                    InlineBanner(
                        title: "未能读取 launchctl 运行态",
                        detail: "本次未能读取 launchctl 列表，当前仅展示静态 plist 与目录元数据线索。",
                        kind: .warning
                    )
                }

                if report.isPartial {
                    InlineBanner(
                        title: "结果不完整",
                        detail: "结果不完整：已达到扫描上限或被取消",
                        kind: .warning
                    )
                }

                CNSegmentedFilterBar(
                    items: [
                        CNSegmentedFilterItem(
                            id: LaunchAgentDeepFindingKind.danglingScheduledJob,
                            title: CNL10n.string("失效定时任务"),
                            badgeCount: count(for: .danglingScheduledJob),
                            isAlert: count(for: .danglingScheduledJob) > 0
                        ),
                        CNSegmentedFilterItem(
                            id: LaunchAgentDeepFindingKind.runtimeGhostExit127,
                            title: CNL10n.string("退出码 127"),
                            badgeCount: count(for: .runtimeGhostExit127),
                            isAlert: count(for: .runtimeGhostExit127) > 0
                        ),
                        CNSegmentedFilterItem(
                            id: LaunchAgentDeepFindingKind.rootResidueFile,
                            title: CNL10n.string("目录残余"),
                            badgeCount: count(for: .rootResidueFile)
                        ),
                        CNSegmentedFilterItem(
                            id: LaunchAgentDeepFindingKind.disabledSupervisorColdWeights,
                            title: CNL10n.string("停用守护与模型"),
                            badgeCount: count(for: .disabledSupervisorColdWeights)
                        )
                    ],
                    selection: $selectedKind
                )

                if filteredFindings.isEmpty {
                    Text("当前分类下没有深度体检发现。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    VStack(spacing: 0) {
                        ForEach(filteredFindings) { finding in
                            findingRow(finding)
                            if finding.id != filteredFindings.last?.id {
                                Rectangle()
                                    .fill(CNTheme.divider)
                                    .frame(height: 0.65)
                            }
                        }
                    }
                }
            }
            .padding(.top, 10)
        }
        .onAppear {
            if filteredFindings.isEmpty,
               let firstPopulated = [
                   LaunchAgentDeepFindingKind.danglingScheduledJob,
                   .runtimeGhostExit127,
                   .rootResidueFile,
                   .disabledSupervisorColdWeights
               ].first(where: { count(for: $0) > 0 }) {
                selectedKind = firstPopulated
            }
        }
        .onDisappear {
            copyResetTask?.cancel()
            copyResetTask = nil
        }
    }

    private func findingRow(_ finding: LaunchAgentDeepFinding) -> some View {
        let isExpanded = expandedFindingIDs.contains(finding.id)
        let titleText = finding.label
            ?? finding.plistPath.map { URL(fileURLWithPath: $0).lastPathComponent }
            ?? finding.targetPath.map { URL(fileURLWithPath: $0).lastPathComponent }
            ?? finding.id
        let primaryReasonText = finding.reasons.first.map { ADELocalizedCopy.deepAuditReason($0) }
            ?? CNL10n.string("仅作只读核对，不自动执行变更。")
        let badgeText = ADELocalizedCopy.evidenceBadgeText(finding.evidence)

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                toggleExpansion(finding.id)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .center, spacing: 8) {
                            Text(verbatim: titleText)
                                .font(.system(size: 12.5, weight: .semibold))
                                .lineLimit(1)
                            evidenceBadge(finding.evidence)
                            Spacer(minLength: 8)
                            if let cold = finding.coldWeights, cold.exclusiveBytes > 0 {
                                Text(CleanNestFormatting.bytes(cold.exclusiveBytes))
                                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(verbatim: titleText)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            HStack(spacing: 6) {
                                evidenceBadge(finding.evidence)
                                if let cold = finding.coldWeights, cold.exclusiveBytes > 0 {
                                    Text(CleanNestFormatting.bytes(cold.exclusiveBytes))
                                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    Text(primaryReasonText)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(CNL10n.format("%1$@，%2$@，%3$@", titleText, badgeText, primaryReasonText))
            .accessibilityValue(CNL10n.string(isExpanded ? "已展开" : "已折叠"))
            .accessibilityHint(CNL10n.string(isExpanded ? "收起详情" : "展开详情"))

            if isExpanded {
                expandedDetailPanel(for: finding)
                    .padding(.bottom, 8)
            }
        }
    }

    private func expandedDetailPanel(for finding: LaunchAgentDeepFinding) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let plistPath = finding.plistPath {
                detailLine(label: "配置文件", value: CleanNestDisplayPath.abbreviatingCurrentHome(plistPath), monospaced: true)
            }
            if let targetPath = finding.targetPath {
                detailLine(label: "目标路径", value: CleanNestDisplayPath.abbreviatingCurrentHome(targetPath), monospaced: true)
            }
            if let interval = finding.startInterval {
                detailLine(
                    label: "触发间隔",
                    value: CNL10n.format("%@ 秒", String(describing: interval)),
                    monospaced: true
                )
            }
            if let fileBytes = finding.fileBytes {
                detailLine(label: "文件大小", value: CleanNestFormatting.bytes(fileBytes), monospaced: true)
            }
            if let modifiedAt = finding.modifiedAt {
                detailLine(
                    label: "修改时间",
                    value: modifiedAt.formatted(date: .abbreviated, time: .shortened),
                    monospaced: false
                )
            }
            if let cold = finding.coldWeights {
                detailLine(
                    label: "关联模型平台",
                    value: cold.platform.displayName,
                    monospaced: false
                )
                detailLine(
                    label: "独占权重大小",
                    value: CleanNestFormatting.bytes(cold.exclusiveBytes),
                    monospaced: true
                )
                detailLine(
                    label: "权重锁定状态",
                    value: CNL10n.string(cold.weightsLocked ? "存在占用或锁定" : "未检测到活跃锁定"),
                    monospaced: false
                )
            }

            if finding.reasons.count > 1 {
                ForEach(Array(finding.reasons.dropFirst()), id: \.self) { reason in
                    Text(ADELocalizedCopy.deepAuditReason(reason))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            // Action boundary: `.uncertain` rows NEVER render any cleanup, delete, or uninstall control.
            if finding.evidence == .verified {
                verifiedReadOnlyActions(for: finding)
            } else {
                uncertainReadOnlyActions(for: finding)
            }
        }
        .padding(10)
        .cnInsetPanel()
    }

    @ViewBuilder
    private func verifiedReadOnlyActions(for finding: LaunchAgentDeepFinding) -> some View {
        HStack(spacing: 10) {
            switch finding.kind {
            case .runtimeGhostExit127:
                if let command = store.launchctlBootoutCommand(for: finding) {
                    Button("复制卸载命令") {
                        store.copyPlainTextToPasteboard(command)
                        triggerCopiedFeedback(for: finding.id)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    if copiedFindingID == finding.id {
                        Label("已复制", systemImage: "checkmark.circle")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(CNTheme.success)
                    }
                }
            case .rootResidueFile:
                if let path = finding.plistPath ?? finding.targetPath, !store.demoMode {
                    Button("在访达中显示") {
                        store.revealArbitraryPathInFinder(path)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            case .disabledSupervisorColdWeights:
                if finding.coldWeights?.weightsLocked != true {
                    Button("前往本地模型") {
                        store.navigateToSpaceSavingDestination(.localModels)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            case .danglingScheduledJob:
                if let path = finding.plistPath, !store.demoMode {
                    Button("在访达中显示") {
                        store.revealArbitraryPathInFinder(path)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            Spacer()
        }
        .padding(.top, 2)
    }

    @ViewBuilder
    private func uncertainReadOnlyActions(for finding: LaunchAgentDeepFinding) -> some View {
        HStack(spacing: 10) {
            if let path = finding.plistPath ?? finding.targetPath, !store.demoMode {
                Button("在访达中显示") {
                    store.revealArbitraryPathInFinder(path)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            Spacer()
        }
        .padding(.top, 2)
    }

    private func evidenceBadge(_ level: AuditEvidenceLevel) -> some View {
        StatusPill(
            text: ADELocalizedCopy.evidenceBadgeText(level),
            symbol: level == .verified ? "checkmark.seal" : "questionmark.circle",
            style: level == .verified ? .success : .warning
        )
    }

    private func detailLine(label: String, value: String, monospaced: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(CNL10n.string(label))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.tertiary)
            Text(verbatim: value)
                .font(monospaced ? .system(size: 11, design: .monospaced) : .system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .truncationMode(.middle)
        }
    }

    private func toggleExpansion(_ id: String) {
        let update = {
            if expandedFindingIDs.contains(id) {
                expandedFindingIDs.remove(id)
            } else {
                expandedFindingIDs.insert(id)
            }
        }
        if reduceMotion {
            update()
        } else {
            withAnimation(.easeInOut(duration: 0.16), update)
        }
    }

    private func triggerCopiedFeedback(for id: String) {
        copyResetTask?.cancel()
        copiedFindingID = id
        copyResetTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if copiedFindingID == id {
                    copiedFindingID = nil
                }
            }
        }
    }
}

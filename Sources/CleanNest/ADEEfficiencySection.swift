import SwiftUI
import CleanNestCore

/// Embedded section in AI Agent Workspace: Context Tax, Automation Precheck, and CI Waste.
/// Strictly follows Dev Guide §4.3–§4.7:
/// - Paper ledger aesthetic (`CNOpenPaperSection` + `CNDetailSection` + `cnInsetPanel`)
/// - Strictly avoids halo cards, hero panels, prism action buttons, or score gauges
/// - Zero mutation controls; read-only copy/reveal/navigation only
struct ADEEfficiencySection: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var expandedPromptIDs: Set<String> = []
    @State private var expandedAutomationIDs: Set<String> = []
    @State private var expandedRepoIDs: Set<String> = []
    @State private var copiedAutomationID: String?
    @State private var copyFeedbackTask: Task<Void, Never>?

    var body: some View {
        CNOpenPaperSection("效能与上下文") {
            headerTrailingControls
        } content: {
            VStack(alignment: .leading, spacing: 14) {
                if let cancelNotice = store.adeInsightCancelNotice {
                    InlineBanner(
                        title: "扫描已取消",
                        detail: cancelNotice,
                        kind: .info,
                        actionTitle: "重新扫描"
                    ) {
                        Task { await store.refreshADEInsights() }
                    }
                }

                if isPartialResult {
                    InlineBanner(
                        title: "结果不完整",
                        detail: "结果不完整：已达到扫描上限或被取消",
                        kind: .warning,
                        actionTitle: "重新扫描"
                    ) {
                        Task { await store.refreshADEInsights() }
                    }
                }

                sectionBody
            }
            .padding(.top, 12)
        }
        .onDisappear {
            copyFeedbackTask?.cancel()
            copyFeedbackTask = nil
        }
    }

    private var isPartialResult: Bool {
        (store.adeContextTaxReport?.isPartial == true)
            || (store.ciWorkflowAuditReport?.status == .partial)
    }

    @ViewBuilder
    private var headerTrailingControls: some View {
        HStack(spacing: 10) {
            if case .scanning = store.adeInsightPhase, store.hasAnyADEInsightReport {
                Text("正在更新")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(CNTheme.accent)
            } else if let capturedAt = store.latestADEInsightCapturedAt {
                Text(CNL10n.format(
                    "上次扫描于 %@",
                    capturedAt.formatted(date: .abbreviated, time: .shortened)
                ))
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(store.isADEInsightStale ? CNTheme.warning : Color.secondary)
            }

            if store.adeInsightPhase.isScanning {
                Button("取消", role: .cancel) {
                    store.cancelADEInsightsScan()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else {
                Button(store.hasAnyADEInsightReport ? "重新扫描" : "扫描") {
                    Task { await store.refreshADEInsights() }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(store.demoMode)
            }
        }
    }

    @ViewBuilder
    private var sectionBody: some View {
        switch store.adeInsightPhase {
        case .idle:
            if store.hasAnyADEInsightReport {
                reportSubsections
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    Text("按只读元数据统计各套 AI 工具常驻指令字节数、自动化空跑与本地 CI 浪费，不读取文件内容。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("开始统计") {
                        Task { await store.refreshADEInsights() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.demoMode)
                }
                .padding(12)
                .cnInsetPanel()
            }

        case .scanning(let startedAt):
            if store.hasAnyADEInsightReport {
                reportSubsections
            } else {
                initialLoadingPlaceholder(startedAt: startedAt)
            }

        case .failed(let failure):
            failureNotice(failure)

        case .ready:
            reportSubsections
        }
    }

    private func initialLoadingPlaceholder(startedAt: Date) -> some View {
        TimelineView(.periodic(from: startedAt, by: 1.0)) { context in
            let elapsed = max(0, Int(context.date.timeIntervalSince(startedAt)))
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "clock")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Text(CNL10n.format(
                        "正在统计指令文件大小…（仅读取元数据，已耗时 %@ 秒）",
                        String(describing: elapsed)
                    ))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    Spacer()
                }
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(CNTheme.surfaceSubtle)
                        .frame(height: 36)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(CNTheme.hairline, lineWidth: 0.6)
                        )
                }
            }
            .padding(12)
            .cnInsetPanel()
        }
    }

    private func failureNotice(_ failure: ADEInsightFailure) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: failure == .homeUnreadable ? "lock.fill" : "exclamationmark.triangle")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(CNTheme.warning)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(failure == .homeUnreadable ? "无法读取用户主目录" : "未能完成效能统计")
                    .font(.system(size: 12.5, weight: .semibold))
                Text(failure == .homeUnreadable
                     ? "系统权限限制导致无法读取主目录元数据，这不是文件不存在；CleanNest 不会猜测文件大小。"
                     : "本次只读统计未能完成，你可以稍后重试。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("重试") {
                Task { await store.refreshADEInsights() }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            if failure == .homeUnreadable {
                Button("文件访问权限") {
                    store.openSettings(.scanAndPrivacy)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(12)
        .cnInsetPanel()
    }

    private var reportSubsections: some View {
        VStack(alignment: .leading, spacing: 14) {
            contextTaxSubsection
            automationPrecheckSubsection
            ciWorkflowSubsection
        }
    }

    // MARK: - Subsection 1: Context Tax

    @ViewBuilder
    private var contextTaxSubsection: some View {
        if let report = store.adeContextTaxReport {
            let detectedHarnesses = Set(report.promptFiles.map(\.harness))
            let totalResidentBytes = report.residentPromptBytes + report.residentFrontmatterBytes
            let summaryLine: String = {
                if detectedHarnesses.isEmpty && report.skills.isEmpty && report.unreadableCount == 0 {
                    return CNL10n.string("没有发现需要处理的项目")
                }
                if detectedHarnesses.isEmpty {
                    return CNL10n.format(
                        "未检测到常驻全局指令文件，技能与可读性审计共记录 %@ 项",
                        String(describing: report.skills.count + report.unreadableCount)
                    )
                }
                return CNL10n.format(
                    "%1$@ 套工具每轮常驻约 %2$@ 指令",
                    String(describing: detectedHarnesses.count),
                    CleanNestFormatting.bytes(totalResidentBytes)
                )
            }()

            CNDetailSection(
                title: "上下文税",
                summary: summaryLine,
                symbol: "text.alignleft",
                initiallyExpanded: true
            ) {
                VStack(alignment: .leading, spacing: 12) {
                    if totalResidentBytes > 0 {
                        contextTaxAllocationStrip(report: report, totalResidentBytes: totalResidentBytes)
                    }

                    // Per-harness rows (installed & missing harnesses clearly distinguished)
                    VStack(spacing: 0) {
                        ForEach(ADEHarness.allCases, id: \.self) { harness in
                            let files = report.promptFiles.filter { $0.harness == harness }
                            if files.isEmpty {
                                missingHarnessRow(harness)
                            } else {
                                ForEach(files) { file in
                                    promptFileRow(file)
                                }
                            }
                            if harness != ADEHarness.allCases.last {
                                Rectangle()
                                    .fill(CNTheme.divider)
                                    .frame(height: 0.65)
                            }
                        }
                    }

                    let oversizedSkills = report.skills.filter {
                        ($0.frontmatterBytes ?? 0) > ADEContextTaxLimits.frontmatterByteBudget
                    }
                    if !oversizedSkills.isEmpty {
                        CNDetailSection(
                            title: "超大技能 frontmatter（超过 1 KB）",
                            summary: CNL10n.format("%@ 个技能的 frontmatter 超过常驻建议预算", String(describing: oversizedSkills.count)),
                            symbol: "doc.badge.ellipsis"
                        ) {
                            VStack(spacing: 0) {
                                ForEach(oversizedSkills) { skill in
                                    skillOversizedRow(skill)
                                    if skill.id != oversizedSkills.last?.id {
                                        Rectangle()
                                            .fill(CNTheme.divider)
                                            .frame(height: 0.65)
                                    }
                                }
                            }
                        }
                    }

                    let driftedSkills = report.skills.filter { skill in
                        skill.syncState == .driftedHardCopy
                            || skill.syncState == .duplicateHardCopyInSync
                            || skill.syncState == .divergentCopies
                            || skill.syncState == .brokenOrOutOfScopeLink
                    }
                    if !driftedSkills.isEmpty {
                        CNDetailSection(
                            title: "技能副本漂移与软链异常",
                            summary: CNL10n.format("%@ 条技能副本或软链需要复核", String(describing: driftedSkills.count)),
                            symbol: "link.badge.plus"
                        ) {
                            VStack(spacing: 0) {
                                ForEach(driftedSkills) { skill in
                                    skillDriftRow(skill)
                                    if skill.id != driftedSkills.last?.id {
                                        Rectangle()
                                            .fill(CNTheme.divider)
                                            .frame(height: 0.65)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func contextTaxAllocationStrip(report: ADEContextTaxReport, totalResidentBytes: Int64) -> some View {
        let harnessTotals: [(ADEHarness, Int64)] = ADEHarness.allCases.compactMap { harness in
            let sum = report.promptFiles
                .filter { $0.harness == harness }
                .reduce(Int64(0)) { $0 + $1.byteCount }
            return sum > 0 ? (harness, sum) : nil
        }
        let voiceOverSummary = harnessTotals
            .map { "\(ADELocalizedCopy.harnessDisplayName($0.0)) \(CleanNestFormatting.bytes($0.1))" }
            .joined(separator: "，")
        let overBudgetBytes = report.promptFiles
            .filter { $0.reasons.contains(.memoryOverByteBudget) || $0.reasons.contains(.memoryOverEntryBudget) }
            .reduce(Int64(0)) { $0 + $1.byteCount }
            + report.skills
                .filter { ($0.frontmatterBytes ?? 0) > ADEContextTaxLimits.frontmatterByteBudget }
                .reduce(Int64(0)) { $0 + Int64($1.frontmatterBytes ?? 0) }
        let barTotal = max(totalResidentBytes, 1)

        return VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    Text(CNL10n.format(
                        "常驻指令 %1$@ · 技能 frontmatter %2$@",
                        CleanNestFormatting.bytes(report.residentPromptBytes),
                        CleanNestFormatting.bytes(report.residentFrontmatterBytes)
                    ))
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    Text(CNL10n.format("约 %@ tokens", formattedTokenCount(report.approximateResidentTokens)))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .help(CNL10n.string("按字节估算，不是分词器结果"))
                    Spacer(minLength: 6)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(CNL10n.format(
                        "常驻指令 %1$@ · 技能 frontmatter %2$@",
                        CleanNestFormatting.bytes(report.residentPromptBytes),
                        CleanNestFormatting.bytes(report.residentFrontmatterBytes)
                    ))
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    Text(CNL10n.format("约 %@ tokens", formattedTokenCount(report.approximateResidentTokens)))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .help(CNL10n.string("按字节估算，不是分词器结果"))
                }
            }

            CNSpectrumAllocationBar(
                totalBytes: barTotal,
                freeBytes: 0,
                candidateBytes: min(barTotal, overBudgetBytes),
                showBoundaryOrb: false
            )
            .frame(height: 12)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(CNL10n.format("各工具常驻指令字节分布：%@", voiceOverSummary))
        }
    }

    private func missingHarnessRow(_ harness: ADEHarness) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "minus.circle")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
            Text(CNL10n.format(
                "未检测到 %@ 的全局指令文件",
                ADELocalizedCopy.harnessDisplayName(harness)
            ))
            .font(.system(size: 11.5))
            .foregroundStyle(.tertiary)
            Spacer()
        }
        .padding(.vertical, 7)
    }

    private func promptFileRow(_ file: ADEPromptFileTax) -> some View {
        let isExpanded = expandedPromptIDs.contains(file.id)
        let isUnreadable = file.reasons.contains(.unreadable)
        let isOverBudget = file.reasons.contains(.memoryOverByteBudget)
            || file.reasons.contains(.memoryOverEntryBudget)
        let harnessName = ADELocalizedCopy.harnessDisplayName(file.harness)
        let roleName = ADELocalizedCopy.promptRoleDisplayName(file.role)
        let titleText: String = {
            if let owner = file.ownerName, !owner.isEmpty {
                return "\(harnessName) · \(owner) · \(roleName)"
            }
            return "\(harnessName) · \(roleName)"
        }()
        let tokenLabel: String? = file.approximateTokens.map {
            CNL10n.format("约 %@ tokens", formattedTokenCount($0))
        }
        let voiceOverSentence: String = {
            let sizePart = isUnreadable
                ? CNL10n.string("无法读取")
                : CleanNestFormatting.bytes(file.byteCount)
            let tokenPart = tokenLabel.map {
                CNL10n.format("，%@（按字节估算，不是分词器结果）", $0)
            } ?? ""
            return CNL10n.format(
                "%1$@，%2$@%3$@，%4$@",
                titleText,
                sizePart,
                tokenPart,
                ADELocalizedCopy.evidenceBadgeText(file.evidence)
            )
        }()

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                togglePromptExpansion(file.id)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            promptRowTitleAndBadges(
                                titleText: titleText,
                                isUnreadable: isUnreadable,
                                isOverBudget: isOverBudget,
                                evidence: file.evidence
                            )
                            Spacer(minLength: 8)
                            promptRowMetrics(file: file, isUnreadable: isUnreadable, tokenLabel: tokenLabel, inlineTokens: true)
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                promptRowTitleAndBadges(
                                    titleText: titleText,
                                    isUnreadable: isUnreadable,
                                    isOverBudget: isOverBudget,
                                    evidence: file.evidence
                                )
                                Spacer(minLength: 8)
                                promptRowMetrics(file: file, isUnreadable: isUnreadable, tokenLabel: nil, inlineTokens: false)
                                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            HStack(spacing: 8) {
                                if let tokenLabel {
                                    Text(tokenLabel)
                                        .font(.system(size: 10.5).monospacedDigit())
                                        .foregroundStyle(.tertiary)
                                        .help(CNL10n.string("按字节估算，不是分词器结果"))
                                }
                                Text(CleanNestDisplayPath.abbreviatingCurrentHome(file.path))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                    }
                }
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(voiceOverSentence)
            .accessibilityValue(CNL10n.string(isExpanded ? "已展开" : "已折叠"))
            .accessibilityHint(CNL10n.string(isExpanded ? "收起详情" : "展开详情"))

            if isExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    Text(CleanNestDisplayPath.abbreviatingCurrentHome(file.path))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)

                    HStack(spacing: 12) {
                        if let lines = file.lineCount {
                            Text(CNL10n.format("行数：%@", String(describing: lines)))
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        if let entries = file.memoryEntryCount {
                            Text(CNL10n.format("MEMORY 条目：%@", String(describing: entries)))
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }

                    ForEach(file.reasons, id: \.self) { reason in
                        Text(ADELocalizedCopy.adeFindingReason(reason))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack {
                        if !store.demoMode, !isUnreadable {
                            Button("在访达中显示") {
                                store.revealArbitraryPathInFinder(file.path)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        Spacer()
                    }
                }
                .padding(10)
                .cnInsetPanel()
                .padding(.bottom, 8)
            }
        }
    }

    private func promptRowTitleAndBadges(
        titleText: String,
        isUnreadable: Bool,
        isOverBudget: Bool,
        evidence: AuditEvidenceLevel
    ) -> some View {
        HStack(spacing: 6) {
            if isUnreadable {
                Image(systemName: "lock.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(CNTheme.warning)
            }
            Text(verbatim: titleText)
                .font(.system(size: 12.5, weight: .medium))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if isOverBudget {
                StatusPill(text: "超出预算", symbol: "exclamationmark.triangle", style: .warning)
            }
            evidencePill(evidence)
        }
    }

    private func promptRowMetrics(
        file: ADEPromptFileTax,
        isUnreadable: Bool,
        tokenLabel: String?,
        inlineTokens: Bool
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if isUnreadable {
                Text("无法读取")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(CNTheme.warning)
            } else {
                Text(CleanNestFormatting.bytes(file.byteCount))
                    .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.primary)
                if inlineTokens, let tokenLabel {
                    Text(tokenLabel)
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .help(CNL10n.string("按字节估算，不是分词器结果"))
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func skillOversizedRow(_ skill: ADESkillTax) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(verbatim: "\(skill.rootName) · \(skill.displayName)")
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    evidencePill(skill.evidence)
                }
                Text(CleanNestDisplayPath.abbreviatingCurrentHome(skill.path))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Text(CleanNestFormatting.bytes(Int64(skill.frontmatterBytes ?? 0)))
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(CNTheme.warning)
                .fixedSize(horizontal: true, vertical: false)
            if !store.demoMode {
                Button("在访达中显示") {
                    store.revealArbitraryPathInFinder(skill.path)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 6)
    }

    private func skillDriftRow(_ skill: ADESkillTax) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(verbatim: "\(skill.rootName) · \(skill.displayName)")
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    StatusPill(
                        text: ADELocalizedCopy.skillInstallForm(skill.installForm),
                        symbol: skill.installForm == .symlink ? "link" : "doc.on.doc",
                        style: .neutral
                    )
                    StatusPill(
                        text: ADELocalizedCopy.skillSyncState(skill.syncState),
                        symbol: nil,
                        style: skill.syncState == .duplicateHardCopyInSync ? .neutral : .warning
                    )
                    evidencePill(skill.evidence)
                }
                Text(CleanNestDisplayPath.abbreviatingCurrentHome(skill.path))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            if !store.demoMode, skill.evidence == .verified {
                Button("在访达中显示") {
                    store.revealArbitraryPathInFinder(skill.path)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 6)
    }

    // MARK: - Subsection 2: Automation Precheck

    @ViewBuilder
    private var automationPrecheckSubsection: some View {
        if let report = store.automationPrecheckReport {
            let summaryLine: String = {
                switch report.availability {
                case .available:
                    if report.missingPrecheckCount > 0 {
                        return CNL10n.format(
                            "%@ 个每小时任务没有预检，无变化时也会唤醒模型",
                            String(describing: report.missingPrecheckCount)
                        )
                    }
                    return CNL10n.string("没有发现需要处理的项目")
                case .orcaNotInstalled:
                    return CNL10n.string("未检测到 Orca，本机未安装或不在默认路径")
                case .untrustedExecutable:
                    return CNL10n.string("无法确认 Orca 可执行文件可信，已停止读取")
                case .commandFailed, .malformedOutput:
                    return CNL10n.string("读取 Orca 自动化列表失败")
                }
            }()

            CNDetailSection(
                title: "自动化空跑",
                summary: summaryLine,
                symbol: "clock.arrow.2.circlepath",
                initiallyExpanded: true
            ) {
                if report.availability != .available {
                    HStack(spacing: 10) {
                        Image(systemName: report.availability == .untrustedExecutable ? "lock.shield" : "info.circle")
                            .font(.system(size: 12.5))
                            .foregroundStyle(report.availability == .untrustedExecutable ? CNTheme.warning : .secondary)
                        Text(summaryLine)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button("重试") {
                            Task { await store.refreshADEInsights() }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(store.demoMode)
                    }
                } else if report.findings.isEmpty {
                    Text("没有发现需要处理的项目")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 0) {
                        ForEach(report.findings) { finding in
                            automationRow(finding)
                            if finding.id != report.findings.last?.id {
                                Rectangle()
                                    .fill(CNTheme.divider)
                                    .frame(height: 0.65)
                            }
                        }
                    }
                }
            }
        }
    }

    private func automationRow(_ finding: AutomationPrecheckFinding) -> some View {
        let isExpanded = expandedAutomationIDs.contains(finding.id)
        let intervalText = ADELocalizedCopy.automationIntervalText(finding.minimumIntervalSeconds)
        let stateText = ADELocalizedCopy.automationStateLabel(finding.state)
        let isCopied = copiedAutomationID == finding.id

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                toggleAutomationExpansion(finding.id)
            } label: {
                HStack(alignment: .center, spacing: 8) {
                    Text(verbatim: finding.displayName)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                    StatusPill(
                        text: stateText,
                        symbol: finding.state == .missingPrecheck
                            ? "exclamationmark.triangle"
                            : (finding.state == .uncertain ? "questionmark.circle" : "checkmark.circle"),
                        style: finding.state == .missingPrecheck
                            ? .warning
                            : (finding.state == .gated ? .success : .neutral)
                    )
                    Spacer(minLength: 8)
                    Text(intervalText)
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: true, vertical: false)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(CNL10n.format("%1$@，%2$@，%3$@", finding.displayName, intervalText, stateText))
            .accessibilityValue(CNL10n.string(isExpanded ? "已展开" : "已折叠"))

            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(finding.reasons, id: \.self) { reason in
                        Text(ADELocalizedCopy.automationReason(reason))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Text("CleanNest 不会修改你的自动化任务；可复制只读状态指纹预检脚本模板后自行审阅启用。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 10) {
                        Button("复制预检模板") {
                            let template = AutomationPrecheckTemplate.fingerprintGate(stateKey: finding.id)
                            store.copyPlainTextToPasteboard(template)
                            triggerCopiedFeedback(for: finding.id)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        if isCopied {
                            Label("已复制", systemImage: "checkmark.circle")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(CNTheme.success)
                        }
                        Spacer()
                    }
                }
                .padding(10)
                .cnInsetPanel()
                .padding(.bottom, 8)
            }
        }
    }

    // MARK: - Subsection 3: CI Workflow Waste

    @ViewBuilder
    private var ciWorkflowSubsection: some View {
        if let report = store.ciWorkflowAuditReport {
            let macOSFindingCount = report.repositories.reduce(0) { acc, repo in
                acc + repo.findings.filter { $0.costClass == .macOSRunner }.count
            }
            let summaryLine: String = {
                switch report.status {
                case .noAuthorizedWorkspace:
                    return CNL10n.string("还没有授权工作区，CI 与缓存分层需要它")
                case .complete, .partial:
                    if report.findingCount == 0 {
                        return CNL10n.string("没有发现需要处理的项目")
                    }
                    return CNL10n.format(
                        "%1$@ 个工作流在只改文档时也会跑（含 %2$@ 个 macOS 运行器）",
                        String(describing: report.findingCount),
                        String(describing: macOSFindingCount)
                    )
                }
            }()

            CNDetailSection(
                title: "CI 浪费",
                summary: summaryLine,
                symbol: "hammer.circle",
                initiallyExpanded: true
            ) {
                if report.status == .noAuthorizedWorkspace {
                    HStack(spacing: 10) {
                        Image(systemName: "folder.badge.questionmark")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                        Text("还没有授权工作区，CI 与缓存分层需要它")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button("前往授权工作区") {
                            store.openSettings(.scanAndPrivacy)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                } else if report.repositories.isEmpty || report.findingCount == 0 {
                    Text("没有发现需要处理的项目")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 0) {
                        ForEach(report.repositories.filter { !$0.findings.isEmpty }) { repo in
                            ciRepositoryRow(repo)
                            if repo.id != report.repositories.filter({ !$0.findings.isEmpty }).last?.id {
                                Rectangle()
                                    .fill(CNTheme.divider)
                                    .frame(height: 0.65)
                            }
                        }
                    }
                }
            }
        }
    }

    private func ciRepositoryRow(_ repo: CIRepositoryAudit) -> some View {
        let isExpanded = expandedRepoIDs.contains(repo.id)
        let hasMacOS = repo.findings.contains { $0.costClass == .macOSRunner }
        let displayPath = CleanNestDisplayPath.abbreviatingCurrentHome(repo.repositoryPath)

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                toggleRepoExpansion(repo.id)
            } label: {
                HStack(alignment: .center, spacing: 8) {
                    Text(verbatim: displayPath)
                        .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if hasMacOS {
                        StatusPill(text: "含 macOS 运行器", symbol: "desktopcomputer", style: .warning)
                    }
                    Spacer(minLength: 8)
                    Text(CNL10n.format("%@ 条发现", String(describing: repo.findings.count)))
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: true, vertical: false)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(CNL10n.format(
                "%1$@，%2$@ 条工作流发现",
                displayPath,
                String(describing: repo.findings.count)
            ))
            .accessibilityValue(CNL10n.string(isExpanded ? "已展开" : "已折叠"))

            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(repo.findings) { finding in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(verbatim: finding.workflowFileName)
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                StatusPill(
                                    text: ADELocalizedCopy.ciCostClassLabel(finding.costClass),
                                    symbol: nil,
                                    style: finding.costClass == .macOSRunner ? .warning : .neutral
                                )
                                evidencePill(finding.evidence)
                            }
                            if !finding.triggers.isEmpty {
                                Text(CNL10n.format("触发事件：%@", finding.triggers.joined(separator: ", ")))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                            Text(ADELocalizedCopy.ciFindingDescription(finding.kind))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Text("防死锁提示：不要在分支保护必过工作流的 on 触发器直接添加 paths-ignore，避免检查永久挂起；建议在 Job 内判定路径并在纯文档变更时切到轻量运行器。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if !store.demoMode {
                        Button("在访达中显示") {
                            let workflowsDir = URL(fileURLWithPath: repo.repositoryPath)
                                .appendingPathComponent(".github/workflows", isDirectory: true)
                            store.revealArbitraryPathInFinder(workflowsDir.path)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(10)
                .cnInsetPanel()
                .padding(.bottom, 8)
            }
        }
    }

    // MARK: - Helpers

    private func evidencePill(_ level: AuditEvidenceLevel) -> some View {
        StatusPill(
            text: ADELocalizedCopy.evidenceBadgeText(level),
            symbol: level == .verified ? "checkmark.seal" : "questionmark.circle",
            style: level == .verified ? .success : .warning
        )
    }

    private func togglePromptExpansion(_ id: String) {
        let update = {
            if expandedPromptIDs.contains(id) {
                expandedPromptIDs.remove(id)
            } else {
                expandedPromptIDs.insert(id)
            }
        }
        if reduceMotion {
            update()
        } else {
            withAnimation(.easeInOut(duration: 0.16), update)
        }
    }

    private func toggleAutomationExpansion(_ id: String) {
        let update = {
            if expandedAutomationIDs.contains(id) {
                expandedAutomationIDs.remove(id)
            } else {
                expandedAutomationIDs.insert(id)
            }
        }
        if reduceMotion {
            update()
        } else {
            withAnimation(.easeInOut(duration: 0.16), update)
        }
    }

    private func toggleRepoExpansion(_ id: String) {
        let update = {
            if expandedRepoIDs.contains(id) {
                expandedRepoIDs.remove(id)
            } else {
                expandedRepoIDs.insert(id)
            }
        }
        if reduceMotion {
            update()
        } else {
            withAnimation(.easeInOut(duration: 0.16), update)
        }
    }

    private func triggerCopiedFeedback(for id: String) {
        copyFeedbackTask?.cancel()
        copiedAutomationID = id
        copyFeedbackTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if copiedAutomationID == id {
                    copiedAutomationID = nil
                }
            }
        }
    }

    private func formattedTokenCount(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        return formatter.string(from: NSNumber(value: value)) ?? String(describing: value)
    }
}

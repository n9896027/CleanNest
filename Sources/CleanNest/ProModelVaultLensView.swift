import SwiftUI
import CleanNestCore

struct ProModelVaultLensView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var drillStack: [SpaceLensNode] = []
    @State private var selectedNodeID: String?
    @State private var hoveredNodeID: String?
    @State private var windowVisible = false
    @State private var occlusionVisible = false

    private var report: AIModelVaultScanReport? {
        store.proModelVaultReport
    }

    private var animates: Bool {
        ThermalMotionPolicy.shouldAnimate(
            windowIsVisible: windowVisible,
            occlusionContainsVisible: occlusionVisible,
            reduceMotion: reduceMotion
        )
    }

    private var currentChildren: [SpaceLensNode] {
        if let top = drillStack.last {
            return top.children
        }
        return report?.rootNodes ?? []
    }

    private var currentTotalBytes: Int64 {
        if let top = drillStack.last {
            return max(top.logicalBytes, top.totalPhysicalBytes)
        }
        guard let report else { return 0 }
        return max(report.totalLogicalBytes, report.totalPhysicalBytes)
    }

    private var inspectedNode: SpaceLensNode? {
        let allVisible = currentChildren + currentChildren.flatMap(\.children)
        if let hoveredNodeID, let found = allVisible.first(where: { $0.id == hoveredNodeID }) {
            return found
        }
        if let selectedNodeID, let found = allVisible.first(where: { $0.id == selectedNodeID }) {
            return found
        }
        return drillStack.last ?? currentChildren.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            lensAndInspectorCard
            duplicateGroupsCard
            if let partials = report?.stalePartialArtifacts, !partials.isEmpty {
                stalePartialsCard(partials)
            }
        }
        .background {
            ThermalHostProbe { visible, occlusion in
                if windowVisible != visible { windowVisible = visible }
                if occlusionVisible != occlusion { occlusionVisible = occlusion }
            }
        }
        .onAppear {
            if store.proModelVaultReport == nil && !store.proModelVaultIsScanning {
                Task { await store.scanProModelVault() }
            }
        }
        .onChange(of: store.proModelVaultReport?.capturedAt) { _, _ in
            drillStack = []
            selectedNodeID = nil
            hoveredNodeID = nil
        }
    }

    // MARK: - Radial Space Lens + Inspector

    private var lensAndInspectorCard: some View {
        SurfaceCard(
            title: "APFS 径向空间透镜",
            symbol: "circle.hexagongrid",
            prominence: .prominent,
            tint: CNTheme.cyan
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 10) {
                    breadcrumbBar
                    Spacer(minLength: 8)
                    if store.proModelVaultIsScanning {
                        ProgressView().controlSize(.small)
                    }
                    Button {
                        Task { await store.scanProModelVault() }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .semibold))
                            Text(CNL10n.string("重新扫描金库"))
                                .font(.system(size: 12, weight: .medium))
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.proModelVaultIsScanning)
                }

                if let report, !report.rootNodes.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 22) {
                            radialLensStage(report: report)
                                .frame(width: 316, height: 316)
                            inspectorPanel(report: report)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        VStack(alignment: .leading, spacing: 16) {
                            radialLensStage(report: report)
                                .frame(width: 296, height: 296)
                                .frame(maxWidth: .infinity, alignment: .center)
                            inspectorPanel(report: report)
                        }
                    }
                } else if store.proModelVaultIsScanning {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(CNL10n.string("正在以只读模式扫描本地 AI 模型目录与 APFS 块共享状态…"))
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 28)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(CNL10n.string("未在常见本地模型目录中检测到权重文件"))
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(CNL10n.string("已检查 HuggingFace、Ollama、LM Studio 与 MLX 默认本地目录。下载本地模型后可在此查看 APFS 共享块与零损克隆去重机会。"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 18)
                }
            }
        }
    }

    private var breadcrumbBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                Button {
                    drillStack = []
                    selectedNodeID = nil
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "externaldrive.connected.to.line.below")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(CNL10n.string("模型金库根目录"))
                            .font(.system(size: 11.5, weight: drillStack.isEmpty ? .semibold : .medium))
                    }
                    .foregroundStyle(drillStack.isEmpty ? CNTheme.accent : .secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        (drillStack.isEmpty ? CNTheme.accent.opacity(0.12) : CNTheme.surfaceSubtle.opacity(0.65)),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)

                ForEach(Array(drillStack.enumerated()), id: \.element.id) { index, crumb in
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                    Button {
                        drillStack = Array(drillStack.prefix(index + 1))
                        selectedNodeID = crumb.id
                    } label: {
                        Text(verbatim: crumb.name)
                            .font(.system(size: 11.5, weight: index == drillStack.count - 1 ? .semibold : .medium))
                            .foregroundStyle(index == drillStack.count - 1 ? CNTheme.accent : .secondary)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                (index == drillStack.count - 1 ? CNTheme.accent.opacity(0.12) : CNTheme.surfaceSubtle.opacity(0.65)),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func radialLensStage(report: AIModelVaultScanReport) -> some View {
        let slices = buildLensSlices(nodes: currentChildren)
        let isDark = colorScheme == .dark
        let centerTitle = drillStack.last?.name ?? CNL10n.string("模型金库")
        let centerPrimary = CleanNestFormatting.bytes(currentTotalBytes)
        let centerSecondary = drillStack.isEmpty
            ? CNL10n.format("共享块 %@", CleanNestFormatting.bytes(report.totalSharedBlockBytes))
            : CNL10n.string("点击返回上级")

        return GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: side / 2, y: side / 2)
            let innerHoleRadius = side * 0.22
            let ring1Outer = side * 0.365
            let ring2Outer = side * 0.48

            ZStack {
                Canvas { context, size in
                    let c = CGPoint(x: size.width / 2, y: size.height / 2)
                    // Subtle optical porcelain/obsidian track rings
                    for radius in [innerHoleRadius, ring1Outer, ring2Outer] {
                        let ringRect = CGRect(
                            x: c.x - radius,
                            y: c.y - radius,
                            width: radius * 2,
                            height: radius * 2
                        )
                        context.stroke(
                            Path(ellipseIn: ringRect),
                            with: .color(isDark ? Color.white.opacity(0.065) : Color(red: 0.45, green: 0.41, blue: 0.37).opacity(0.11)),
                            lineWidth: 0.75
                        )
                    }

                    for slice in slices {
                        let isHighlighted = slice.node.id == hoveredNodeID || slice.node.id == selectedNodeID
                        let rInner = slice.depth == 0 ? innerHoleRadius + 4 : ring1Outer + 4
                        let rOuter = slice.depth == 0 ? ring1Outer - 2 : ring2Outer - 2
                        let gapAngle = slice.endAngle - slice.startAngle > 0.08 ? 0.018 : 0.004
                        var path = Path()
                        path.addArc(
                            center: c,
                            radius: rOuter + (isHighlighted ? 3 : 0),
                            startAngle: .radians(slice.startAngle + gapAngle),
                            endAngle: .radians(slice.endAngle - gapAngle),
                            clockwise: false
                        )
                        path.addArc(
                            center: c,
                            radius: rInner,
                            startAngle: .radians(slice.endAngle - gapAngle),
                            endAngle: .radians(slice.startAngle + gapAngle),
                            clockwise: true
                        )
                        path.closeSubpath()

                        let fillOpacity: Double = isHighlighted
                            ? (isDark ? 0.92 : 0.88)
                            : (slice.depth == 0 ? (isDark ? 0.70 : 0.68) : (isDark ? 0.46 : 0.44))
                        context.fill(path, with: .color(slice.color.opacity(fillOpacity)))
                        context.stroke(
                            path,
                            with: .color(isHighlighted
                                ? (isDark ? Color.white.opacity(0.85) : Color.white)
                                : (isDark ? Color.black.opacity(0.45) : Color.white.opacity(0.85))),
                            lineWidth: isHighlighted ? 1.4 : 0.8
                        )
                    }
                }
                .frame(width: side, height: side)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        let hit = hitTestSlice(
                            at: location,
                            center: center,
                            innerHoleRadius: innerHoleRadius,
                            ring1Outer: ring1Outer,
                            ring2Outer: ring2Outer,
                            slices: slices
                        )
                        hoveredNodeID = hit?.node.id
                    case .ended:
                        hoveredNodeID = nil
                    }
                }
                .onTapGesture { location in
                    let dist = hypot(location.x - center.x, location.y - center.y)
                    if dist <= innerHoleRadius {
                        if !drillStack.isEmpty {
                            drillStack.removeLast()
                            selectedNodeID = drillStack.last?.id
                        }
                        return
                    }
                    if let hit = hitTestSlice(
                        at: location,
                        center: center,
                        innerHoleRadius: innerHoleRadius,
                        ring1Outer: ring1Outer,
                        ring2Outer: ring2Outer,
                        slices: slices
                    ) {
                        selectedNodeID = hit.node.id
                        if hit.node.isDirectory && !hit.node.children.isEmpty {
                            if animates {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                    drillStack.append(hit.node)
                                }
                            } else {
                                drillStack.append(hit.node)
                            }
                        }
                    }
                }

                // Center ceramic / obsidian hub
                VStack(spacing: 3) {
                    Text(verbatim: centerTitle)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: innerHoleRadius * 1.65)
                    Text(verbatim: centerPrimary)
                        .font(.system(size: 15.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    Text(verbatim: centerSecondary)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(drillStack.isEmpty ? CNTheme.accent : .secondary)
                        .lineLimit(1)
                }
                .allowsHitTesting(false)
            }
            .frame(width: side, height: side)
        }
    }

    private func inspectorPanel(report: AIModelVaultScanReport) -> some View {
        let node = inspectedNode
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(CNL10n.string("当前检视目录"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(verbatim: node?.name ?? CNL10n.string("模型金库"))
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                if let node, node.isDirectory, !node.children.isEmpty, drillStack.last?.id != node.id {
                    Button(CNL10n.string("钻取子目录")) {
                        drillStack.append(node)
                        selectedNodeID = node.id
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            if let node {
                Text(verbatim: ProPrivacyRedactor.redact(node.path))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .textSelection(.enabled)

                HStack(spacing: 10) {
                    lensMetricBox(
                        titleKey: "逻辑体积",
                        value: CleanNestFormatting.bytes(node.logicalBytes),
                        tint: .primary
                    )
                    lensMetricBox(
                        titleKey: "独立物理占用",
                        value: CleanNestFormatting.bytes(node.exclusivePhysicalBytes),
                        tint: CNTheme.accent
                    )
                    lensMetricBox(
                        titleKey: "APFS 共享块",
                        value: CleanNestFormatting.bytes(node.sharedBlockBytes),
                        tint: CNTheme.violet
                    )
                }

                // Visual comparison bar between exclusive physical and shared CoW blocks
                let denom = max(Int64(1), node.exclusivePhysicalBytes + node.sharedBlockBytes)
                let sharedRatio = Double(node.sharedBlockBytes) / Double(denom)
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(CNL10n.format("文件计数：%d", node.fileCount))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(CNL10n.format("CoW 共享占比 %.0f%%", sharedRatio * 100))
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(CNTheme.violet)
                    }
                    GeometryReader { barGeo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(CNTheme.surfaceSubtle)
                            HStack(spacing: 1.5) {
                                Capsule()
                                    .fill(CNTheme.accent.opacity(0.85))
                                    .frame(width: max(4, barGeo.size.width * CGFloat(1.0 - sharedRatio)))
                                if sharedRatio > 0.01 {
                                    Capsule()
                                        .fill(CNTheme.violet.opacity(0.88))
                                        .frame(width: max(4, barGeo.size.width * CGFloat(sharedRatio)))
                                }
                            }
                        }
                    }
                    .frame(height: 7)
                }

                if node.isDirectory {
                    Rectangle().fill(CNTheme.divider).frame(height: 0.7)
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(CNL10n.string("Time Machine 备份排除"))
                                .font(.system(size: 12.5, weight: .semibold))
                            Text(CNL10n.string("写入用户态扩展属性，避免百 GB 模型权重重复挤爆外置备份盘。"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        Toggle(
                            CNL10n.string("Time Machine 备份排除"),
                            isOn: Binding(
                                get: { node.isTimeMachineExcluded },
                                set: { next in
                                    Task {
                                        await store.setModelDirectoryTimeMachineExcluded(next, path: node.path)
                                    }
                                }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(CNHaloToggleStyle(width: 40, height: 22))
                    }
                }
            }

            Rectangle().fill(CNTheme.divider).frame(height: 0.7)

            HStack(spacing: 14) {
                Text(CNL10n.format("已扫目录：%d 处", report.scannedRoots.count))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Text(CNL10n.format("可零损去重：%@", CleanNestFormatting.bytes(report.totalEstimatedCoWReclaimableBytes)))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(report.totalEstimatedCoWReclaimableBytes > 0 ? CNTheme.success : .secondary)
                Spacer()
                Text(CNL10n.string("点击扇区可下钻，点击圆心返回"))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func lensMetricBox(titleKey: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(CNL10n.string(titleKey))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(verbatim: value)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(CNTheme.surfaceSubtle.opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Duplicate Weight Groups (APFS CoW Clonefile Dedup)

    private var duplicateGroupsCard: some View {
        let groups = report?.duplicateGroups ?? []
        let totalSave = report?.totalEstimatedCoWReclaimableBytes ?? 0
        return SurfaceCard(
            title: "AI 模型重复权重 · APFS 零损克隆去重",
            symbol: "doc.on.doc",
            tint: CNTheme.violet
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Text(CNL10n.string("同一 APFS 卷内跨工具重复保存的大权重文件，经全量流式 SHA-256 校验后使用原子 clonefile(2) 共享物理块，逻辑路径零改动、推理无感知。"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    StatusPill(
                        text: totalSave > 0
                            ? CNL10n.format("可零损释放 %@", CleanNestFormatting.bytes(totalSave))
                            : CNL10n.string("已无重复权重"),
                        symbol: totalSave > 0 ? "sparkles" : "checkmark.circle",
                        style: totalSave > 0 ? .success : .neutral
                    )
                }

                if groups.isEmpty {
                    Text(CNL10n.string("当前模型金库未发现可进一步 CoW 合并的跨目录重复大权重。"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    VStack(spacing: 10) {
                        ForEach(groups) { group in
                            duplicateGroupRow(group)
                        }
                    }
                }
            }
        }
    }

    private func duplicateGroupRow(_ group: ModelDuplicateCandidateGroup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: group.files.first?.fileName ?? group.id)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                    Text(CNL10n.format(
                        "单文件 %@ · 共 %d 份相同指纹 · 预计释放 %@ 物理块",
                        CleanNestFormatting.bytes(group.fileSizeBytes),
                        group.files.count,
                        CleanNestFormatting.bytes(group.estimatedReclaimablePhysicalBytes)
                    ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 10)
                CNCeramicActionButton(
                    title: store.proLicenseOverview.isProUnlocked ? "一键 APFS 零损去重" : "解锁并零损去重",
                    symbol: "square.on.square.intersection.dashed",
                    disabled: store.proIsExecutingAction
                ) {
                    Task { await store.deduplicateModelGroup(group) }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(group.files.enumerated()), id: \.element.id) { index, file in
                    HStack(spacing: 6) {
                        CNTelemetryTag(text: index == 0 ? "CANONICAL" : "CLONE->")
                        Text(verbatim: ProPrivacyRedactor.redact(file.path))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 6)
                        Text(verbatim: CleanNestFormatting.bytes(file.allocatedBytes))
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(12)
        .background(CNTheme.surfaceSubtle.opacity(colorScheme == .dark ? 0.55 : 0.62), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(CNTheme.hairline, lineWidth: 0.7)
        )
    }

    // MARK: - Stale Partial Artifacts

    private func stalePartialsCard(_ partials: [ModelStalePartialArtifact]) -> some View {
        SurfaceCard(
            title: "中断下载残片清单（只读核查）",
            symbol: "exclamationmark.triangle",
            tint: CNTheme.warning
        ) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(partials) { item in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: item.fileName)
                                .font(.system(size: 12.5, weight: .semibold))
                            Text(verbatim: ProPrivacyRedactor.redact(item.path))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer(minLength: 8)
                        Text(verbatim: CleanNestFormatting.bytes(item.allocatedBytes))
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(CNTheme.warning)
                        Button(CNL10n.string("在访达中定位")) {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    // MARK: - Radial Geometry Helpers

    private struct LensSlice: Identifiable {
        let id: String
        let node: SpaceLensNode
        let depth: Int
        let startAngle: Double
        let endAngle: Double
        let color: Color
    }

    private func buildLensSlices(nodes: [SpaceLensNode]) -> [LensSlice] {
        let palette: [Color] = [
            CNTheme.accent,
            CNTheme.cyan,
            CNTheme.violet,
            CNTheme.haloCoral,
            CNTheme.haloAmber,
            CNTheme.mint
        ]
        let total = max(Int64(1), nodes.reduce(Int64(0)) { $0 + max($1.logicalBytes, $1.totalPhysicalBytes) })
        var cursor = -Double.pi / 2
        var result: [LensSlice] = []

        for (idx, node) in nodes.enumerated() {
            let weight = Double(max(node.logicalBytes, node.totalPhysicalBytes)) / Double(total)
            let span = max(0.06, weight * Double.pi * 2.0)
            let start = cursor
            let end = min(-Double.pi / 2 + Double.pi * 2.0, cursor + span)
            let baseColor = palette[idx % palette.count]
            result.append(
                LensSlice(
                    id: "d0:\(node.id)",
                    node: node,
                    depth: 0,
                    startAngle: start,
                    endAngle: end,
                    color: baseColor
                )
            )

            if !node.children.isEmpty {
                let childTotal = max(Int64(1), node.children.reduce(Int64(0)) { $0 + max($1.logicalBytes, $1.totalPhysicalBytes) })
                var subCursor = start
                for child in node.children.prefix(8) {
                    let childWeight = Double(max(child.logicalBytes, child.totalPhysicalBytes)) / Double(childTotal)
                    let childSpan = max(0.025, childWeight * (end - start))
                    let childEnd = min(end, subCursor + childSpan)
                    result.append(
                        LensSlice(
                            id: "d1:\(child.id)",
                            node: child,
                            depth: 1,
                            startAngle: subCursor,
                            endAngle: childEnd,
                            color: baseColor
                        )
                    )
                    subCursor = childEnd
                }
            }
            cursor = end
        }
        return result
    }

    private func hitTestSlice(
        at point: CGPoint,
        center: CGPoint,
        innerHoleRadius: CGFloat,
        ring1Outer: CGFloat,
        ring2Outer: CGFloat,
        slices: [LensSlice]
    ) -> LensSlice? {
        let dx = point.x - center.x
        let dy = point.y - center.y
        let radius = hypot(dx, dy)
        let targetDepth: Int
        if radius >= innerHoleRadius && radius <= ring1Outer {
            targetDepth = 0
        } else if radius > ring1Outer && radius <= ring2Outer {
            targetDepth = 1
        } else {
            return nil
        }

        var angle = atan2(dy, dx)
        if angle < -Double.pi / 2 {
            angle += Double.pi * 2.0
        }
        return slices.first { slice in
            slice.depth == targetDepth && angle >= slice.startAngle && angle <= slice.endAngle
        }
    }
}

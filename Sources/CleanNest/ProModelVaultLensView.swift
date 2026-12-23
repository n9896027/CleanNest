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

    private var activeNodeID: String? {
        let allVisible = currentChildren + currentChildren.flatMap(\.children)
        if let hoveredNodeID, allVisible.contains(where: { $0.id == hoveredNodeID }) {
            return hoveredNodeID
        }
        if let selectedNodeID, allVisible.contains(where: { $0.id == selectedNodeID }) {
            return selectedNodeID
        }
        return currentChildren.first?.id
    }

    private var inspectedNode: SpaceLensNode? {
        let allVisible = currentChildren + currentChildren.flatMap(\.children)
        if let activeNodeID, let found = allVisible.first(where: { $0.id == activeNodeID }) {
            return found
        }
        return drillStack.last ?? currentChildren.first
    }

    private var mutedCaptionColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.62) : Color(red: 0.38, green: 0.39, blue: 0.42)
    }

    private func lensPaletteColor(at index: Int) -> Color {
        let isDark = colorScheme == .dark
        let darkPalette: [Color] = [
            Color(red: 0.220, green: 0.741, blue: 0.973), // Glacial Cyan
            Color(red: 0.204, green: 0.827, blue: 0.600), // Emerald Teal
            Color(red: 0.961, green: 0.647, blue: 0.145), // Warm Amber
            Color(cgColor: InstrumentOptics.color(0xD4B483)),
            Color(red: 0.984, green: 0.443, blue: 0.522), // Coral Rose
            Color(red: 0.376, green: 0.647, blue: 0.980)  // Cobalt Blue
        ]
        let lightPalette: [Color] = [
            Color(red: 0.133, green: 0.475, blue: 0.659), // Deep Celadon
            Color(red: 0.114, green: 0.541, blue: 0.420), // Jade Green
            Color(red: 0.769, green: 0.471, blue: 0.071), // Kiln Amber
            Color(cgColor: InstrumentOptics.color(0x8E7452)),
            Color(red: 0.784, green: 0.290, blue: 0.369), // Cinnabar Rose
            Color(red: 0.231, green: 0.435, blue: 0.831)  // Ultramarine
        ]
        let palette = isDark ? darkPalette : lightPalette
        return palette[index % palette.count]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            duplicateGroupsCard
                .id("pro-model-vault-duplicates")
            ProSameVolumeSpacePlanCard()
            lensAndInspectorCard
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
            prominence: .standard,
            tint: CNTheme.cyan
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 10) {
                    breadcrumbBar
                    Spacer(minLength: 8)
                    if store.proModelVaultIsScanning {
                        StaticBusyIndicator().controlSize(.small)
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
                    InstrumentPanel(title: CNL10n.string("目录占用分布"), style: .relief,
                                    rows: currentChildren.prefix(4).map { node in
                        .init(title: node.name, value: CleanNestFormatting.bytes(node.totalPhysicalBytes),
                              detail: "", reading: .init(amount: Double(node.totalPhysicalBytes), finish: .titanium))
                    })
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 20) {
                            radialLensStage(report: report)
                                .frame(width: 288, height: 288)
                            inspectorPanel(report: report)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        VStack(alignment: .leading, spacing: 14) {
                            radialLensStage(report: report)
                                .frame(width: 276, height: 276)
                                .frame(maxWidth: .infinity, alignment: .center)
                            inspectorPanel(report: report)
                        }
                    }
                } else if store.proModelVaultIsScanning {
                    HStack(spacing: 10) {
                        StaticBusyIndicator().controlSize(.small)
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
                        .foregroundStyle(mutedCaptionColor)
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
        let highlightedID = activeNodeID
        let centerTitle = drillStack.last?.name ?? CNL10n.string("模型金库")
        let centerPrimary = CleanNestFormatting.bytes(currentTotalBytes)
        let centerSecondary = drillStack.isEmpty
            ? CNL10n.format("共享块 %@", CleanNestFormatting.bytes(report.totalSharedBlockBytes))
            : CNL10n.string("点击返回上级")

        return GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: side / 2, y: side / 2)
            let innerHoleRadius = side * 0.22
            let ring1Outer = side * 0.36
            let ring2Outer = side * 0.465

            ZStack {
                Canvas { context, size in
                    let c = CGPoint(x: size.width / 2, y: size.height / 2)
                    // Subtle optical track guide rings
                    for radius in [innerHoleRadius, ring1Outer, ring2Outer] {
                        let ringRect = CGRect(
                            x: c.x - radius,
                            y: c.y - radius,
                            width: radius * 2,
                            height: radius * 2
                        )
                        context.stroke(
                            Path(ellipseIn: ringRect),
                            with: .color(isDark ? Color.white.opacity(0.08) : Color(red: 0.45, green: 0.41, blue: 0.37).opacity(0.12)),
                            lineWidth: 0.7
                        )
                    }

                    // Draw non-highlighted slices first, then highlighted slice on top so stroke & offset stay crisp
                    let orderedSlices = slices.sorted { lhs, rhs in
                        let lHi = (lhs.node.id == highlightedID || lhs.parentID == highlightedID)
                        let rHi = (rhs.node.id == highlightedID || rhs.parentID == highlightedID)
                        if lHi != rHi { return !lHi }
                        return lhs.depth < rhs.depth
                    }

                    for slice in orderedSlices {
                        let isDirectHit = slice.node.id == highlightedID
                        let isChildOfHit = slice.depth == 1 && slice.parentID == highlightedID
                        let outerOffset: CGFloat = isDirectHit ? 5.0 : (isChildOfHit ? 3.0 : 0.0)
                        let rInner = slice.depth == 0 ? innerHoleRadius + 3 : ring1Outer + 3
                        let rOuter = (slice.depth == 0 ? ring1Outer - 1.5 : ring2Outer - 1.5) + outerOffset
                        let gapAngle = slice.endAngle - slice.startAngle > 0.08 ? 0.009 : 0.003

                        var path = Path()
                        path.addArc(
                            center: c,
                            radius: rOuter,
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

                        let fillOpacity: Double
                        if isDirectHit {
                            fillOpacity = isDark ? 0.96 : 0.92
                        } else if isChildOfHit {
                            fillOpacity = isDark ? 0.68 : 0.64
                        } else if slice.depth == 0 {
                            fillOpacity = isDark ? 0.66 : 0.64
                        } else {
                            fillOpacity = isDark ? 0.38 : 0.36
                        }

                        context.fill(path, with: .color(slice.color.opacity(fillOpacity)))

                        let strokeColor: Color = isDirectHit
                            ? (isDark ? Color.white.opacity(0.95) : Color(red: 0.09, green: 0.11, blue: 0.15).opacity(0.75))
                            : (isChildOfHit
                                ? (isDark ? Color.white.opacity(0.45) : Color.white.opacity(0.90))
                                : (isDark ? Color.white.opacity(0.14) : Color.white.opacity(0.78)))
                        let strokeWidth: CGFloat = isDirectHit ? 2.0 : (isChildOfHit ? 1.0 : 0.65)
                        context.stroke(path, with: .color(strokeColor), lineWidth: strokeWidth)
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
                            ring2Outer: ring2Outer + 6,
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
                        returnToParent()
                        return
                    }
                    if let hit = hitTestSlice(
                        at: location,
                        center: center,
                        innerHoleRadius: innerHoleRadius,
                        ring1Outer: ring1Outer,
                        ring2Outer: ring2Outer + 6,
                        slices: slices
                    ) {
                        activateSlice(hit.node)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(CNL10n.string("模型目录空间占用环形图"))
                .accessibilityValue(CNL10n.format("%@，共 %@，%d 个扇区", centerTitle, centerPrimary, slices.count))
                .accessibilityHint(CNL10n.string("选择扇区查看占用，再次选择目录可进入下一级。"))
                .accessibilityActions {
                    if !drillStack.isEmpty {
                        Button(CNL10n.string("返回上级目录")) { returnToParent() }
                    }
                    ForEach(slices) { slice in
                        let node = slice.node
                        let size = CleanNestFormatting.bytes(max(node.logicalBytes, node.totalPhysicalBytes))
                        Button(CNL10n.format("检视 %@，%@", node.name, size)) {
                            hoveredNodeID = nil
                            activateSlice(node)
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

    private func returnToParent() {
        guard !drillStack.isEmpty else { return }
        drillStack.removeLast()
        selectedNodeID = drillStack.last?.id
    }

    private func activateSlice(_ node: SpaceLensNode) {
        if selectedNodeID == node.id && node.isDirectory && !node.children.isEmpty {
            if animates {
                staticUpdate { drillStack.append(node) }
            } else {
                drillStack.append(node)
            }
        } else {
            selectedNodeID = node.id
        }
    }

    private func inspectorPanel(report: AIModelVaultScanReport) -> some View {
        let node = inspectedNode
        return VStack(alignment: .leading, spacing: 9) {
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
                    Button {
                        drillStack.append(node)
                        selectedNodeID = node.children.first?.id ?? node.id
                    } label: {
                        HStack(spacing: 4) {
                            Text(CNL10n.string("钻取子目录"))
                                .font(.system(size: 11.5, weight: .semibold))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .bold))
                        }
                        .foregroundStyle(CNTheme.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            CNTheme.accent.opacity(colorScheme == .dark ? 0.16 : 0.10),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().strokeBorder(CNTheme.accent.opacity(0.38), lineWidth: 0.8)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            if let node {
                Text(verbatim: ProPrivacyRedactor.redact(node.path))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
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
                        tint: CNTheme.mint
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
                        Text(CNL10n.format("共享块占比 %.0f%%", sharedRatio * 100))
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(CNTheme.mint)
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
                                        .fill(CNTheme.mint.opacity(0.88))
                                        .frame(width: max(4, barGeo.size.width * CGFloat(sharedRatio)))
                                }
                            }
                        }
                    }
                    .frame(height: 6.5)
                }

                if node.isDirectory {
                    Rectangle().fill(CNTheme.divider).frame(height: 0.7)
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(CNL10n.string("Time Machine 备份排除"))
                                .font(.system(size: 12.5, weight: .semibold))
                            Text(CNL10n.string("标记不纳入 Time Machine 备份（免管理员权限），避免百 GB 模型权重重复挤爆外置备份盘。"))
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
                        .toggleStyle(CNHaloToggleStyle(width: 42, height: 23))
                    }
                }
            }

            // Compact synchronized color-legend directory list (bidirectional selection with radial slices)
            if !currentChildren.isEmpty {
                Rectangle().fill(CNTheme.divider).frame(height: 0.7)
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(CNL10n.string("已扫描模型目录色标图例"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(CNL10n.string("独立物理占用 · 写时复制共享"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(mutedCaptionColor)
                    }
                    VStack(spacing: 4) {
                        ForEach(Array(currentChildren.enumerated()), id: \.element.id) { idx, child in
                            legendRow(child: child, color: lensPaletteColor(at: idx))
                        }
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
                Text(CNL10n.string(drillStack.isEmpty ? "点击扇区或图例切换检视目录" : "点击圆心返回上级"))
                    .font(.system(size: 11))
                    .foregroundStyle(mutedCaptionColor)
            }
        }
    }

    private func legendRow(child: SpaceLensNode, color: Color) -> some View {
        let isSelected = activeNodeID == child.id
        let denom = max(Int64(1), child.exclusivePhysicalBytes + child.sharedBlockBytes)
        let sharedRatio = Double(child.sharedBlockBytes) / Double(denom)

        return Button {
            selectedNodeID = child.id
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(color)
                    .frame(width: 8.5, height: 8.5)
                Text(verbatim: child.name)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text(verbatim: CleanNestFormatting.bytes(child.exclusivePhysicalBytes))
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? .primary : .secondary)
                ZStack(alignment: .leading) {
                    Capsule().fill(CNTheme.surfaceSubtle)
                    Capsule()
                        .fill(CNTheme.mint.opacity(0.85))
                        .frame(width: max(sharedRatio > 0.01 ? 4 : 0, 44 * CGFloat(sharedRatio)))
                }
                .frame(width: 44, height: 5)
                Text(String(format: "%.0f%%", sharedRatio * 100))
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(sharedRatio > 0.01 ? CNTheme.mint : mutedCaptionColor)
                    .frame(width: 30, alignment: .trailing)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .fill(
                        isSelected
                            ? color.opacity(colorScheme == .dark ? 0.16 : 0.11)
                            : CNTheme.surfaceSubtle.opacity(colorScheme == .dark ? 0.36 : 0.42)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .strokeBorder(
                        isSelected ? color.opacity(0.60) : Color.clear,
                        lineWidth: 0.9
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
        }
        .buttonStyle(.plain)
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
        .padding(.vertical, 7.5)
        .background(CNTheme.surfaceSubtle.opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Duplicate Weight Groups (APFS CoW Clonefile Dedup)

    private var duplicateGroupsCard: some View {
        let groups = report?.duplicateGroups ?? []
        let totalSave = report?.totalEstimatedCoWReclaimableBytes ?? 0
        return SurfaceCard(
            title: "AI 模型重复权重 · APFS 零损克隆去重",
            symbol: "doc.on.doc",
            tint: CNTheme.mint
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Text(CNL10n.string("同一 APFS 卷内跨工具重复保存的大权重文件，经全量流式 SHA-256 校验后以写时复制无损共享物理数据块，逻辑路径零改动、推理无感知。"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    StatusPill(
                        text: totalSave > 0
                            ? CNL10n.format("可零损释放 %@", CleanNestFormatting.bytes(totalSave))
                            : CNL10n.string("已无重复权重"),
                        symbol: nil,
                        style: totalSave > 0 ? .success : .neutral,
                        showDot: false
                    )
                }

                if groups.isEmpty {
                    Text(CNL10n.string("当前模型金库未发现可进一步写时复制合并的跨目录重复大权重。"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    VStack(spacing: 10) {
                        ForEach(Array(groups.enumerated()), id: \.element.id) { idx, group in
                            duplicateGroupRow(group, isPrimaryAction: idx == 0)
                        }
                    }
                }
            }
        }
    }

    private func duplicateGroupRow(_ group: ModelDuplicateCandidateGroup, isPrimaryAction: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: group.files.first?.fileName ?? group.id)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                    Text(CNL10n.format(
                        "单文件 %@ · 共 %d 份相同指纹 · 预计零损释放 %@ 物理块",
                        CleanNestFormatting.bytes(group.fileSizeBytes),
                        group.files.count,
                        CleanNestFormatting.bytes(group.estimatedReclaimablePhysicalBytes)
                    ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 10)
                if isPrimaryAction {
                    CNProPrimaryActionButton(
                        title: store.proLicenseOverview.isProUnlocked ? "执行无损克隆去重" : "解锁并执行去重",
                        symbol: "square.on.square.intersection.dashed",
                        disabled: store.proIsExecutingAction
                    ) {
                        Task { await store.deduplicateModelGroup(group) }
                    }
                } else {
                    Button {
                        Task { await store.deduplicateModelGroup(group) }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "square.on.square.intersection.dashed")
                                .font(.system(size: 11, weight: .semibold))
                            Text(CNL10n.string(store.proLicenseOverview.isProUnlocked ? "执行无损克隆去重" : "解锁并执行去重"))
                                .font(.system(size: 12, weight: .semibold))
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .disabled(store.proIsExecutingAction)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(group.files.enumerated()), id: \.element.id) { index, file in
                    let isCanonical = index == 0
                    HStack(spacing: 7) {
                        Text(CNL10n.string(isCanonical ? "基准副本" : "重复副本"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(isCanonical ? CNTheme.accent : CNTheme.warning)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(
                                (isCanonical ? CNTheme.accent : CNTheme.warning)
                                    .opacity(colorScheme == .dark ? 0.16 : 0.11),
                                in: RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            )
                        Text(verbatim: ProPrivacyRedactor.redact(file.path))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 6)
                        if isCanonical {
                            Text(verbatim: CleanNestFormatting.bytes(file.allocatedBytes))
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        } else {
                            Text(CNL10n.format("可零损释放 %@", CleanNestFormatting.bytes(file.allocatedBytes)))
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(CNTheme.success)
                        }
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
        let parentID: String?
        let depth: Int
        let startAngle: Double
        let endAngle: Double
        let color: Color
    }

    private func buildLensSlices(nodes: [SpaceLensNode]) -> [LensSlice] {
        let total = max(Int64(1), nodes.reduce(Int64(0)) { $0 + max($1.logicalBytes, $1.totalPhysicalBytes) })
        var cursor = -Double.pi / 2
        var result: [LensSlice] = []

        for (idx, node) in nodes.enumerated() {
            let weight = Double(max(node.logicalBytes, node.totalPhysicalBytes)) / Double(total)
            let span = max(0.06, weight * Double.pi * 2.0)
            let start = cursor
            let end = min(-Double.pi / 2 + Double.pi * 2.0, cursor + span)
            let baseColor = lensPaletteColor(at: idx)
            result.append(
                LensSlice(
                    id: "d0:\(node.id)",
                    node: node,
                    parentID: nil,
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
                            parentID: node.id,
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

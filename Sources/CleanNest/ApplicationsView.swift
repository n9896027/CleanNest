import AppKit
import SwiftUI
import UniformTypeIdentifiers
import CleanNestCore

struct ApplicationsView: View {
    private enum ApplicationsTabSection: String, CaseIterable, Identifiable {
        case installed = "已安装 App"
        case orphaned = "孤立残留"

        var id: String { rawValue }
    }

    @EnvironmentObject private var store: AppStore
    @FocusState private var searchFieldFocused: Bool
    @State private var selectedTab: ApplicationsTabSection = .installed
    @State private var searchText = ""
    @State private var sortOrder: ApplicationSortOrder = .name
    @State private var includeLeftovers = true
    @State private var showingUninstallChecklistPreview = false
    @State private var confirmingUninstall = false
    @State private var confirmingOrphanedTrash = false
    @State private var showingCompactDetail = false
    @State private var isDropTargeted = false

    private var displayedApplications: [InstalledApplication] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching: [InstalledApplication]
        if query.isEmpty {
            matching = store.applications
        } else {
            matching = store.applications.filter {
                $0.name.localizedCaseInsensitiveContains(query)
                    || ($0.bundleIdentifier?.localizedCaseInsensitiveContains(query) ?? false)
            }
        }
        return ApplicationScanner.sort(matching, by: sortOrder)
    }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(
                title: "应用卸载",
                subtitle: selectedTab == .installed
                    ? "选择一个 App，或拖入 .app 只读预览依赖地图；也可按体积和上次打开排序。"
                    : "仅检查 4 个安全目录中带精确反向 DNS、超过 30 天且经六重未安装核验的残留。"
            ) {
                HStack(spacing: 10) {
                    CNSegmentedFilterBar(
                        items: ApplicationsTabSection.allCases.map { tab in
                            CNSegmentedFilterItem(
                                id: tab,
                                title: tabLabel(for: tab)
                            )
                        },
                        selection: $selectedTab
                    )

                    if selectedTab == .installed {
                        CNCeramicActionButton(
                            title: store.applicationsHaveScanned ? "重新扫描" : "扫描 App",
                            symbol: "arrow.clockwise",
                            disabled: store.isWorking
                        ) {
                            Task { await store.scanApplications() }
                        }
                    } else {
                        CNCeramicActionButton(
                            title: store.orphanedLeftoversHaveScanned ? "重新扫描残留" : "扫描孤立残留",
                            symbol: "arrow.clockwise",
                            disabled: store.isWorking || store.orphanedLeftoversIsScanning
                        ) {
                            Task { await store.scanOrphanedLeftovers() }
                        }
                    }
                }
            }
            .padding(CNTheme.pagePadding)
            .padding(.bottom, 14)

            if selectedTab == .orphaned {
                orphanedLeftoversWorkspace
            } else {
                installedApplicationsWorkspace
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            Button("聚焦搜索") {
                if selectedTab != .installed {
                    selectedTab = .installed
                }
                showingCompactDetail = false
                DispatchQueue.main.async {
                    searchFieldFocused = true
                }
            }
            .keyboardShortcut("f", modifiers: .command)
            .frame(width: 0, height: 0)
            .opacity(0.001)
            .accessibilityHidden(true)
        }
        .onAppear {
            if searchText != store.applicationSearch {
                searchText = store.applicationSearch
            }
            if sortOrder != store.applicationSortOrder {
                sortOrder = store.applicationSortOrder
            }
        }
        .onChange(of: searchText) { _, newValue in
            DispatchQueue.main.async {
                if store.applicationSearch != newValue {
                    store.applicationSearch = newValue
                }
            }
        }
        .onChange(of: sortOrder) { _, newValue in
            DispatchQueue.main.async {
                if store.applicationSortOrder != newValue {
                    store.applicationSortOrder = newValue
                }
            }
        }
        .onChange(of: store.applicationSearch) { _, newValue in
            if searchText != newValue {
                searchText = newValue
            }
        }
        .onChange(of: store.applicationSortOrder) { _, newValue in
            if sortOrder != newValue {
                sortOrder = newValue
            }
        }
        .alert(CNL10n.format("卸载 %@？", store.selectedApplication?.name ?? CNL10n.string("这个 App")), isPresented: $confirmingUninstall) {
            Button("返回检查", role: .cancel) {
                store.cancelUninstallConfirmationPlan()
            }
            Button(CNL10n.string(requiresAdministratorAuthentication ? "认证并移到废纸篓" : "移到废纸篓"), role: .destructive) {
                Task { await store.uninstallSelectedApplication(includeLeftovers: includeLeftovers) }
            }
        } message: {
            let count = includeLeftovers ? selectedRelatedCount : 0
            if requiresAdministratorAuthentication {
                Text(CNL10n.format("这个 App 由系统或其他管理员账户安装。下一步 macOS 会显示原生管理员认证；CleanNest 不会读取或保存密码。认证成功并确认 App 已进入废纸篓后，才会处理 %d 个相关项目。", count))
            } else {
                Text(CNL10n.format("App 本体和 %d 个相关项目将移到废纸篓。只有确认 App 本体成功后，CleanNest 才会处理相关项目。", count))
            }
        }
        .alert(
            CNL10n.format("将 %d 项孤立残留移到废纸篓？", store.selectedOrphanedLeftoverIDs.count),
            isPresented: $confirmingOrphanedTrash
        ) {
            Button("返回检查", role: .cancel) { }
            Button("移到废纸篓", role: .destructive) {
                Task { await store.trashSelectedOrphanedLeftovers() }
            }
        } message: {
            Text(CNL10n.format(
                "所选项目合计 %@，将经过安全路径、文件身份与活跃占用复核后移入废纸篓；清空前可随时恢复。",
                CleanNestFormatting.bytes(store.selectedOrphanedLeftoverBytes)
            ))
        }
    }

    private func tabLabel(for tab: ApplicationsTabSection) -> String {
        switch tab {
        case .installed:
            return CNL10n.string("已安装 App")
        case .orphaned:
            if store.orphanedLeftoversHaveScanned && !store.orphanedLeftovers.isEmpty {
                return CNL10n.format("孤立残留（%d）", store.orphanedLeftovers.count)
            }
            return CNL10n.string("孤立残留")
        }
    }

    @ViewBuilder
    private var installedApplicationsWorkspace: some View {
        VStack(spacing: 0) {
            if let session = store.applicationUninstallSession,
               store.selectedApplication?.id != session.applicationID {
                ApplicationUninstallResultCard(
                    session: session,
                    canRetry: store.canRetryApplicationUninstallRelatedFiles,
                    reveal: {
                        if let url = session.applicationTrashURL { store.revealInFinder(url) }
                    },
                    retry: {
                        Task { await store.retryApplicationUninstallRelatedFiles() }
                    }
                )
                .padding(.horizontal, CNTheme.pagePadding)
                .padding(.bottom, 12)
            }

            applicationDropZoneBar
                .padding(.horizontal, CNTheme.pagePadding)
                .padding(.bottom, 12)

            if let dropMessage = store.applicationDropMessage {
                InlineBanner(
                    title: store.applicationDropMessageIsWarning ? "未能预览拖入项目" : "只读依赖预览已载入",
                    detail: dropMessage,
                    kind: store.applicationDropMessageIsWarning ? .warning : .info
                )
                .padding(.horizontal, CNTheme.pagePadding)
                .padding(.bottom, 12)
            }

            if !store.applicationsHaveScanned && store.selectedApplication == nil {
                EmptyPanel(
                    symbol: "square.grid.3x3.square",
                    title: "读取已安装的 App",
                    detail: "扫描只读取应用名称、版本、Bundle ID、磁盘大小和可选的 Spotlight 上次打开时间，不会卸载任何内容。",
                    actionTitle: "扫描已安装 App"
                ) {
                    Task { await store.scanApplications() }
                }
                .padding(.horizontal, CNTheme.pagePadding)
                .padding(.bottom, CNTheme.pagePadding)
            } else if store.applications.isEmpty && store.selectedApplication == nil {
                EmptyPanel(
                    symbol: "app.badge.checkmark",
                    title: "没有找到可管理的 App",
                    detail: "CleanNest 当前检查 /Applications 和当前账户的 Applications 文件夹。"
                )
                .padding(.horizontal, CNTheme.pagePadding)
                .padding(.bottom, CNTheme.pagePadding)
            } else if store.applications.isEmpty, store.selectedApplication != nil {
                applicationDetail
            } else {
                GeometryReader { proxy in
                    if proxy.size.width < 780 {
                        if showingCompactDetail, store.selectedApplication != nil {
                            compactApplicationDetail
                        } else {
                            applicationList(compact: true)
                        }
                    } else {
                        HSplitView {
                            applicationList(compact: false)
                                .frame(minWidth: 280, idealWidth: 330, maxWidth: 420)
                            applicationDetail
                                .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .onAppear {
                            if showingCompactDetail {
                                DispatchQueue.main.async {
                                    showingCompactDetail = false
                                }
                            }
                        }
                    }
                }
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDroppedApplicationProviders(providers)
        }
    }

    private var applicationDropZoneBar: some View {
        HStack(spacing: 10) {
            Image(systemName: isDropTargeted ? "arrow.down.circle.fill" : "square.and.arrow.down")
                .foregroundStyle(isDropTargeted ? CNTheme.accent : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("拖入 .app 只读预览依赖地图")
                    .font(.caption.weight(.semibold))
                Text("拖放只会打开现有依赖预览，绝不会发起卸载或改动任何文件。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button("选择 .app…") {
                store.chooseApplicationForReadOnlyPreview()
            }
            .cnSecondaryGlassButton(size: .small)
            .disabled(store.isWorking)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            isDropTargeted ? CNTheme.accent.opacity(0.10) : CNTheme.surfaceSubtle.opacity(0.55),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(
                    isDropTargeted ? CNTheme.accent : CNTheme.divider,
                    style: StrokeStyle(lineWidth: isDropTargeted ? 1.5 : 0.8, dash: [5, 3])
                )
        )
    }

    private func handleDroppedApplicationProviders(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let resolvedURL: URL?
            if let data = item as? Data {
                resolvedURL = URL(dataRepresentation: data, relativeTo: nil)
            } else if let url = item as? URL {
                resolvedURL = url
            } else if let nsURL = item as? NSURL {
                resolvedURL = nsURL as URL
            } else {
                resolvedURL = nil
            }
            guard let url = resolvedURL else { return }
            Task { @MainActor in
                selectedTab = .installed
                showingCompactDetail = true
                await store.previewDroppedApplication(at: url)
            }
        }
        return true
    }

    private var orphanedLeftoversWorkspace: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    InlineBanner(
                        title: "严格证据门控范围",
                        detail: "只检查 ~/Library 下的 Caches、Saved Application State、HTTPStorages、Preferences 中带精确反向 DNS 名称且 ≥ 30 天未修改的条目；自动排除 com.apple.*、已知嵌入式 SDK 与活跃运行时缓存，递归比对所有嵌套组件与运行进程；独立 4 KB 偏好文件严格隔离为只读参考，绝不触碰 Application Support 或 Group Containers。",
                        kind: .info
                    )

                    if let message = store.orphanedLeftoversMessage {
                        InlineBanner(
                            title: store.orphanedLeftoversMessageIsWarning ? "部分孤立残留未移动" : "孤立残留检查状态",
                            detail: message,
                            kind: store.orphanedLeftoversMessageIsWarning ? .warning : .success,
                            actionTitle: store.lastOrphanedCleanupExecutionID != nil ? "查看恢复账本" : nil,
                            action: store.lastOrphanedCleanupExecutionID.map { recordID in
                                { store.openCleanupExecutionLedger(recordID: recordID) }
                            }
                        )
                    }

                    if store.orphanedLeftoversIsScanning {
                        SurfaceCard(title: "正在交叉验证孤立残留", symbol: "magnifyingglass") {
                            HStack(spacing: 12) {
                                StaticBusyIndicator().controlSize(.small)
                                Text("正在比对 LaunchServices、已安装与嵌套组件、全部运行进程与 LaunchAgents；不会改动任何文件。")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 8)
                        }
                    } else if !store.orphanedLeftoversHaveScanned {
                        EmptyPanel(
                            symbol: "app.badge",
                            title: "扫描 Finder 拖删后遗留的孤立残留",
                            detail: "所有候选项默认不勾选，确认前不会移动任何文件，处理一律走废纸篓、身份复核并记入恢复账本。",
                            actionTitle: "扫描孤立残留"
                        ) {
                            Task { await store.scanOrphanedLeftovers() }
                        }
                    } else if store.orphanedLeftovers.isEmpty {
                        EmptyPanel(
                            symbol: "checkmark.seal",
                            title: "未发现孤立残留",
                            detail: "在 4 个限定目录中没有发现同时具备非偏好目录佐证、未安装与嵌套组件交叉验证且超过 30 天未修改的项目。",
                            actionTitle: "重新扫描残留"
                        ) {
                            Task { await store.scanOrphanedLeftovers() }
                        }
                    } else {
                        SurfaceCard(title: "可核验的孤立残留", symbol: "app.badge") {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(CNL10n.format("共 %d 项（默认不勾选，不提供一键全选，请逐项核对）", store.orphanedLeftovers.count))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Button("清空选择") {
                                        store.clearOrphanedLeftoverSelection()
                                    }
                                    .cnGhostPillButton(size: .mini)
                                    .disabled(store.selectedOrphanedLeftoverIDs.isEmpty)
                                }

                                Divider()

                                VStack(spacing: 0) {
                                    ForEach(Array(store.orphanedLeftovers.enumerated()), id: \.element.id) { index, item in
                                        orphanedLeftoverRow(item)
                                        if index < store.orphanedLeftovers.count - 1 {
                                            Divider().padding(.leading, 34)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if store.orphanedLeftoversHaveScanned && !store.standaloneOrphanedPreferences.isEmpty {
                        CNDetailSection(
                            title: CNL10n.format("独立偏好设置（%d 项 · 仅只读参考）", store.standaloneOrphanedPreferences.count),
                            summary: "缺少缓存或状态目录佐证，多为 4 KB 配置文件，已与清理列表隔离",
                            symbol: "doc.text.magnifyingglass",
                            initiallyExpanded: false
                        ) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("这些独立 .plist 缺少配套缓存或窗口状态佐证，可能来自命令行工具、扩展或嵌套组件；为避免误重置配置，CleanNest 仅提供 Finder 定位，不提供批量勾选或清理。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Divider()
                                VStack(spacing: 0) {
                                    ForEach(Array(store.standaloneOrphanedPreferences.enumerated()), id: \.element.id) { index, item in
                                        standalonePreferenceReferenceRow(item)
                                        if index < store.standaloneOrphanedPreferences.count - 1 {
                                            Divider()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: CNTheme.contentMaxWidth, alignment: .leading)
                .padding(.horizontal, CNTheme.pagePadding)
                .padding(.bottom, store.orphanedLeftovers.isEmpty ? 136 : 152)
            }
            .cnFloatingNavScrollMask()

            if !store.orphanedLeftovers.isEmpty {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(CNL10n.format("已选 %d 项孤立残留", store.selectedOrphanedLeftoverIDs.count))
                            .font(.system(size: 13, weight: .semibold))
                            .monospacedDigit()
                        Text(CleanNestFormatting.bytes(store.selectedOrphanedLeftoverBytes))
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("清空选择") {
                        store.clearOrphanedLeftoverSelection()
                    }
                    .cnSecondaryGlassButton(size: .small)
                    .disabled(store.selectedOrphanedLeftoverIDs.isEmpty)
                    Button {
                        confirmingOrphanedTrash = true
                    } label: {
                        Label("移到废纸篓…", systemImage: "trash")
                    }
                    .cnDestructiveGlassButton(size: .regular)
                    .disabled(store.selectedOrphanedLeftoverIDs.isEmpty || store.isWorking)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .cnLiquidGlass(cornerRadius: CNSurfaceTokens.cardRadius, interactive: true)
                .padding(.horizontal, CNTheme.pagePadding)
                .padding(.bottom, 86)
            }
        }
    }

    private func orphanedLeftoverRow(_ item: OrphanedLeftoverItem) -> some View {
        let isSelected = Binding(
            get: { store.selectedOrphanedLeftoverIDs.contains(item.id) },
            set: { newValue in
                guard newValue != store.selectedOrphanedLeftoverIDs.contains(item.id) else { return }
                DispatchQueue.main.async {
                    if newValue != store.selectedOrphanedLeftoverIDs.contains(item.id) {
                        store.toggleOrphanedLeftover(item)
                    }
                }
            }
        )
        return HStack(alignment: .top, spacing: 10) {
            Toggle("", isOn: isSelected)
                .labelsHidden()
                .toggleStyle(.checkbox)
                .accessibilityLabel(CNL10n.format("选择 %@", item.name))
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.bundleIdentifier)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    StatusPill(text: item.location.displayName, symbol: "folder", style: .neutral)
                    StatusPill(text: CNL10n.format("%d 天未改", item.inactiveDays), symbol: "clock", style: .warning)
                }
                Text(displayPath(item.url.path))
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(item.verificationSummary.joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Text(CleanNestFormatting.bytes(item.allocatedBytes))
                .font(.caption.weight(.semibold))
                .monospacedMetric()
            Button {
                store.revealInFinder(item.url)
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.borderless)
            .help("在 Finder 中查看")
            .accessibilityLabel(CNL10n.format("在 Finder 中查看 %@", item.name))
        }
        .padding(.vertical, 10)
    }

    private func standalonePreferenceReferenceRow(_ item: OrphanedLeftoverItem) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.bundleIdentifier)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    StatusPill(text: CNL10n.format("%d 天未改", item.inactiveDays), symbol: "clock", style: .neutral)
                }
                Text(displayPath(item.url.path))
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Text(CleanNestFormatting.bytes(item.allocatedBytes))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
            Button {
                store.revealInFinder(item.url)
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.borderless)
            .help("在 Finder 中查看")
            .accessibilityLabel(CNL10n.format("在 Finder 中查看 %@", item.name))
        }
        .padding(.vertical, 8)
    }

    private var selectedRemovalRequirement: ApplicationRemovalRequirement? {
        guard let application = store.selectedApplication else { return nil }
        return store.applicationRemovalRequirement(for: application)
    }

    private var requiresAdministratorAuthentication: Bool {
        selectedRemovalRequirement == .administratorAuthentication
    }

    private func applicationList(compact: Bool) -> some View {
        let filtered = displayedApplications
        return VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索 App 或 Bundle ID", text: $searchText)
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
                .frame(height: 34)
                .background(CNTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(CNTheme.divider, lineWidth: 0.7))

                CNSegmentedFilterBar(
                    items: ApplicationSortOrder.allCases,
                    selection: $sortOrder
                ) { order in
                    CNL10n.string(order.rawValue)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            if filtered.isEmpty,
               !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("没有匹配的 App")
                        .font(.subheadline.weight(.semibold))
                    Text("换个关键词，或清除搜索查看全部应用。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("清除搜索") {
                        searchText = ""
                    }
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(20)
            } else if compact {
                List(filtered) { application in
                    Button {
                        showingCompactDetail = true
                        Task { await store.chooseApplication(application) }
                    } label: {
                        ApplicationListRow(
                            application: application,
                            sortOrder: sortOrder,
                            disambiguateBundleName: shouldDisambiguate(application),
                            isSelected: store.selectedApplication?.id == application.id,
                            showsDisclosure: true
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(CNL10n.format("打开 %@ 的卸载详情", application.name))
                }
                .listStyle(.inset)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filtered) { application in
                            let isSelected = store.selectedApplication?.id == application.id
                            Button {
                                guard !isSelected else { return }
                                Task { await store.chooseApplication(application) }
                            } label: {
                                ApplicationListRow(
                                    application: application,
                                    sortOrder: sortOrder,
                                    disambiguateBundleName: shouldDisambiguate(application),
                                    isSelected: isSelected
                                )
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
                    .padding(.bottom, 136)
                }
                .cnFloatingNavScrollMask()
            }
        }
        .background(Color.clear)
    }

    private var compactApplicationDetail: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    showingCompactDetail = false
                } label: {
                    Label("返回 App 列表", systemImage: "chevron.left")
                }
                .cnGhostPillButton(size: .small)
                .keyboardShortcut(.cancelAction)
                Spacer()
            }
            .padding(.horizontal, CNTheme.pagePadding)
            .padding(.vertical, 10)
            CNOpticalDivider()
            applicationDetail
        }
    }

    @ViewBuilder
    private var applicationDetail: some View {
        if let application = store.selectedApplication {
            let isRunning = store.applicationIsRunning(application)
            let removalRequirement = store.applicationRemovalRequirement(for: application)
            let needsAdminAuth = removalRequirement == .administratorAuthentication
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .center, spacing: 16) {
                        BundleIcon(path: application.url.path)
                            .frame(width: 68, height: 68)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 8) {
                                Text(application.name)
                                    .font(.system(size: 22, weight: .semibold))
                                    .tracking(-0.4)
                                if isRunning {
                                    StatusPill(text: "正在运行", symbol: "play.fill", style: .warning)
                                }
                            }
                            Text(application.bundleIdentifier ?? "未提供 Bundle ID")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                            Text(CNL10n.format(
                                "版本 %@ · %@ · 上次打开：%@",
                                application.version ?? CNL10n.string("未知"),
                                CleanNestFormatting.bytes(application.allocatedBytes),
                                application.lastUsedAt.map { CNL10n.age(CleanNestFormatting.age(from: $0)) } ?? CNL10n.string("未知")
                            ))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            store.revealInFinder(application.url)
                        } label: {
                            Label("Finder", systemImage: "folder")
                        }
                        .cnGlassButton()
                    }

                    if isRunning {
                        InlineBanner(
                            title: CNL10n.format("请先退出 %@", String(describing: application.name)),
                            detail: "CleanNest 不会静默强制结束正在运行的 App。",
                            kind: .warning,
                            actionTitle: "请求退出"
                        ) {
                            store.askApplicationToQuit(application)
                        }
                    }

                    if needsAdminAuth {
                        InlineBanner(
                            title: "需要管理员认证",
                            detail: "此 App 不是当前账户所有。确认卸载后，macOS 会用原生窗口完成认证；CleanNest 不会看到、读取或保存你的密码。",
                            kind: .info
                        )
                    } else if removalRequirement == nil {
                        InlineBanner(
                            title: "App 状态已经变化",
                            detail: "当前路径无法通过安全校验。请重新扫描；CleanNest 不会对未知目标尝试卸载。",
                            kind: .warning,
                            actionTitle: "重新扫描"
                        ) {
                            Task { await store.scanApplications() }
                        }
                    }

                    if !store.fullDiskAccessProbePassed {
                        InlineBanner(
                            title: "受保护的相关文件尚未检查",
                            detail: "为避免连续授权弹窗，CleanNest 已跳过 Application Support、Containers 和 Group Containers；当前列表只包含能够安全读取的位置。",
                            kind: .warning,
                            actionTitle: "前往设置页"
                        ) {
                            store.openSettings(.scanAndPrivacy)
                        }
                    }

                    if store.applicationDependencyGraphIsLoading {
                        SurfaceCard(title: "正在建立依赖地图", symbol: "point.3.connected.trianglepath.dotted") {
                            HStack(spacing: 12) {
                                StaticBusyIndicator().controlSize(.small)
                                Text("正在核对代码签名、Launch Services、相关目录与 launchd 配置；不会改动文件。")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 10)
                        }
                    } else if let graph = store.selectedApplicationDependencyGraph,
                              graph.applicationID == application.id {
                        ApplicationDependencyMapCard(
                            graph: graph,
                            includeRemovableItems: $includeLeftovers,
                            selectedIDs: store.selectedApplicationDependencyIDs,
                            setSelected: store.setApplicationDependencySelected,
                            reveal: store.revealInFinder
                        )

                        CNDetailSection(
                            title: "安全与验证信息",
                            summary: "身份、注册与卸载步骤都将在执行前再次核验",
                            symbol: "checkmark.shield"
                        ) {
                            VStack(alignment: .leading, spacing: 14) {
                                ApplicationIdentityEvidenceCard(graph: graph)
                                ApplicationUninstallFlowCard(
                                    session: store.applicationUninstallSession?.applicationID == application.id
                                        ? store.applicationUninstallSession
                                        : nil,
                                    applicationIsRunning: isRunning,
                                    requiresAuthentication: needsAdminAuth
                                )
                            }
                        }
                    }

                    CNDetailSection(
                        title: "恢复与边界",
                        summary: "只移到废纸篓；共享、系统和归属不明的项目不会处理",
                        symbol: "arrow.uturn.backward.circle"
                    ) {
                        Text("当前版本不执行永久删除。完成后会显示 App 与相关文件各自的恢复位置。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, CNTheme.pagePadding)
                .padding(.bottom, 140)
            }
            .cnFloatingNavScrollMask()
            .safeAreaInset(edge: .bottom, spacing: 0) {
                let privateCount = includeLeftovers ? selectedRelatedCount : 0
                let protectedCount = store.selectedApplicationDependencyGraph?
                    .nodes.filter { $0.ownership != .applicationOwned }.count ?? 0
                let selectedPrivateNodes = store.selectedApplicationDependencyGraph?
                    .separatelyRemovableNodes
                    .filter { includeLeftovers && store.selectedApplicationDependencyIDs.contains($0.id) } ?? []

                VStack(alignment: .leading, spacing: 10) {
                    if showingUninstallChecklistPreview {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("本次移入废纸篓清单预览")
                                    .font(.caption.weight(.semibold))
                                Spacer()
                                Button("收起") {
                                    showingUninstallChecklistPreview = false
                                }
                                .cnGhostPillButton(size: .mini)
                            }
                            Text(CNL10n.format("• 应用本体：%@", application.name))
                                .font(.caption)
                            ForEach(selectedPrivateNodes.prefix(6)) { node in
                                Text(CNL10n.format("• 私有项：%@（%@）", node.name, CleanNestFormatting.bytes(node.allocatedBytes)))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            if selectedPrivateNodes.count > 6 {
                                Text(CNL10n.format("…以及其他 %d 项私有文件", selectedPrivateNodes.count - 6))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                            }
                            if protectedCount > 0 {
                                Text(CNL10n.format("另有 %d 项共享/系统受保护项保持原位，绝不勾选或移除。", protectedCount))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(CNTheme.success)
                            }
                        }
                        .cnOpticalInnerBlock(padding: 10)
                    }

                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(CNL10n.format(
                                "1 个应用本体 · 已选 %d 项私有项 · 受保护 %d 项",
                                privateCount,
                                protectedCount
                            ))
                                .font(.system(size: 12.5, weight: .semibold))
                                .monospacedDigit()
                            Text(CNL10n.string(needsAdminAuth ? "先由 macOS 完成管理员认证，再移到废纸篓" : "全部移到废纸篓；受保护与共享项自动保留"))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(showingUninstallChecklistPreview ? "隐藏清单" : "展开清单") {
                            showingUninstallChecklistPreview.toggle()
                        }
                        .cnSecondaryGlassButton(size: .small)

                        Button {
                            if store.prepareUninstallConfirmationPlan(includeLeftovers: includeLeftovers) != nil {
                                confirmingUninstall = true
                            }
                        } label: {
                            Label(
                                CNL10n.format(
                                    needsAdminAuth ? "认证并卸载 %@" : "卸载 %@",
                                    application.name
                                ),
                                systemImage: "trash"
                            )
                        }
                        .cnDestructiveGlassButton(size: .regular)
                        .disabled(
                            isRunning
                                || store.isWorking
                                || removalRequirement == nil
                                || store.selectedApplicationDependencyGraph?.applicationID != application.id
                        )
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .cnLiquidGlass(cornerRadius: CNSurfaceTokens.cardRadius, interactive: true)
                .padding(.horizontal, 18)
                .padding(.bottom, 86)
            }
        } else {
            EmptyPanel(
                symbol: "cursorarrow.click",
                title: "选择一个 App",
                detail: "右侧会显示应用本体、相关文件、预计大小和恢复方式。"
            )
            .padding(CNTheme.pagePadding)
        }
    }

    private var selectedRelatedCount: Int {
        guard includeLeftovers, let graph = store.selectedApplicationDependencyGraph else { return 0 }
        return graph.separatelyRemovableNodes.reduce(0) {
            $0 + (store.selectedApplicationDependencyIDs.contains($1.id) ? 1 : 0)
        }
    }

    private func shouldDisambiguate(_ application: InstalledApplication) -> Bool {
        if application.url.pathExtension.lowercased() != "app" { return true }
        let matchingCount = store.applications.reduce(0) { count, item in
            count + (item.name.caseInsensitiveCompare(application.name) == .orderedSame ? 1 : 0)
        }
        return matchingCount > 1
    }
}

private struct ApplicationListRow: View {
    let application: InstalledApplication
    var sortOrder: ApplicationSortOrder = .name
    var disambiguateBundleName = false
    var isSelected = false
    var showsDisclosure = false

    private var lastOpenedText: String {
        application.lastUsedAt.map { CNL10n.age(CleanNestFormatting.age(from: $0)) }
            ?? CNL10n.string("未知")
    }

    private var subtitleText: String {
        if sortOrder == .lastOpened {
            let openedPart = CNL10n.format("上次打开：%@", lastOpenedText)
            guard disambiguateBundleName else { return openedPart }
            return "\(openedPart) · \(application.url.lastPathComponent)"
        }
        let versionPart = application.version.map { CNL10n.format("版本 %@", String(describing: $0)) }
            ?? CNL10n.string("版本未知")
        guard disambiguateBundleName else { return versionPart }
        return "\(versionPart) · \(application.url.lastPathComponent)"
    }

    var body: some View {
        HStack(spacing: 10) {
            BundleIcon(path: application.url.path)
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(application.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Text(subtitleText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 5)
            Text(CleanNestFormatting.bytes(application.allocatedBytes))
                .font(.caption.weight(.medium))
                .monospacedMetric()
                .foregroundStyle(.secondary)
            if showsDisclosure {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 4)
        .background(
            isSelected ? CNTheme.accent.opacity(0.1) : Color.clear,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
    }
}

private struct ApplicationIdentityEvidenceCard: View {
    let graph: ApplicationDependencyGraph

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 8) {
                    StatusPill(
                        text: graph.codeSignature.status.displayName,
                        symbol: signatureSymbol,
                        style: signatureStyle
                    )
                    StatusPill(
                        text: graph.registration.scannedPathIsRegistered ? "路径已登记" : "登记路径待复核",
                        symbol: graph.registration.scannedPathIsRegistered ? "checkmark.circle" : "exclamationmark.circle",
                        style: graph.registration.scannedPathIsRegistered ? .success : .warning
                    )
                    Spacer()
                }

                EvidenceLine(
                    title: "签名身份",
                    value: [
                        graph.codeSignature.signingIdentifier,
                        graph.codeSignature.teamIdentifier.map { "Team \($0)" }
                    ].compactMap { $0 }.joined(separator: " · ").nonEmpty ?? "未取得可展示的签名身份"
                )
                EvidenceLine(title: "代码签名", value: graph.codeSignature.diagnostic)
                EvidenceLine(title: "系统登记", value: graph.registration.diagnostic)
                if !graph.registration.registeredURLs.isEmpty {
                    EvidenceLine(
                        title: "登记位置",
                        value: graph.registration.registeredURLs
                            .prefix(2)
                            .map { displayPath($0.path) }
                            .joined(separator: " · ")
                    )
                }
        }
        .padding(.vertical, 4)
    }

    private var signatureSymbol: String {
        graph.codeSignature.status == .valid ? "checkmark.seal.fill" : "exclamationmark.triangle"
    }

    private var signatureStyle: StatusPill.Style {
        switch graph.codeSignature.status {
        case .valid: return .success
        case .unsigned, .unavailable: return .warning
        case .invalid: return .danger
        }
    }
}

private struct EvidenceLine: View {
    let title: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 68, alignment: .leading)
            Text(value)
                .font(.caption)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }
}

private struct ApplicationUninstallFlowCard: View {
    let session: ApplicationUninstallSession?
    let applicationIsRunning: Bool
    let requiresAuthentication: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("卸载步骤")
                .font(.subheadline.weight(.semibold))
            VStack(spacing: 0) {
                ForEach(ApplicationUninstallStage.allCases, id: \.self) { stage in
                    let step = session?.steps.first { $0.stage == stage }
                    ApplicationUninstallFlowRow(
                        stage: stage,
                        state: step?.state,
                        previewDetail: previewDetail(for: stage)
                    )
                    if stage != ApplicationUninstallStage.allCases.last { Divider().padding(.leading, 34) }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func previewDetail(for stage: ApplicationUninstallStage) -> String {
        switch stage {
        case .quitApplication:
            return applicationIsRunning ? "等待你先保存工作并请求退出" : "执行时再次确认 App 没有运行"
        case .revalidateIdentity:
            return "核对路径、设备号、文件号、所有者与 Bundle ID"
        case .authenticate:
            return requiresAuthentication ? "需要 macOS 原生管理员认证" : "当前账户预计无需管理员认证"
        case .confirmApplicationTrash:
            return "未确认 App 本体进入废纸篓前，相关文件保持零变更"
        case .removeRelatedFiles:
            return "只处理你勾选且能证明为 App 私有的项目"
        case .finalReview:
            return "列出恢复位置、未完成项和可重试项"
        }
    }
}

private struct ApplicationUninstallFlowRow: View {
    let stage: ApplicationUninstallStage
    let state: ApplicationUninstallStageState?
    let previewDetail: String

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Group {
                if case .running? = state {
                    StaticBusyIndicator().controlSize(.mini)
                } else {
                    Image(systemName: symbol)
                        .foregroundStyle(tint)
                }
            }
            .frame(width: 20, height: 20)

            VStack(alignment: .leading, spacing: 3) {
                Text(stage.displayName)
                    .font(.subheadline.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 8)
            if let statusText {
                Text(statusText)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(tint)
            }
        }
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        guard let state else { return previewDetail }
        switch state {
        case .pending, .running: return previewDetail
        case .succeeded(let value), .skipped(let value), .failed(let value): return value
        }
    }

    private var statusText: String? {
        guard let state else { return "待执行" }
        switch state {
        case .pending: return "待执行"
        case .running: return "进行中"
        case .succeeded: return "完成"
        case .skipped: return "跳过"
        case .failed: return "未完成"
        }
    }

    private var symbol: String {
        guard let state else { return "circle" }
        switch state {
        case .pending: return "circle"
        case .running: return "arrow.clockwise"
        case .succeeded: return "checkmark.circle.fill"
        case .skipped: return "minus.circle.fill"
        case .failed: return "xmark.circle.fill"
        }
    }

    private var tint: Color {
        guard let state else { return .secondary }
        switch state {
        case .pending: return .secondary
        case .running: return CNTheme.accent
        case .succeeded: return CNTheme.success
        case .skipped: return .secondary
        case .failed: return CNTheme.danger
        }
    }
}

private struct ApplicationDependencyMapCard: View {
    let graph: ApplicationDependencyGraph
    @Binding var includeRemovableItems: Bool
    let selectedIDs: Set<String>
    let setSelected: (String, Bool) -> Void
    let reveal: (URL) -> Void

    var body: some View {
        SurfaceCard(title: "卸载范围", symbol: "app.badge.checkmark") {
            VStack(alignment: .leading, spacing: 15) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("一并处理已确认归属的私有文件")
                            .font(.subheadline.weight(.semibold))
                        Text(scopeSummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $includeRemovableItems)
                        .labelsHidden()
                        .toggleStyle(CNHaloToggleStyle(width: 40, height: 22))
                        .accessibilityLabel(CNL10n.string("一并处理已确认归属的私有文件"))
                }
                .padding(12)
                .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10))

                if !applicationOwnedNodes.isEmpty {
                    DependencyOwnershipSection(
                        ownership: .applicationOwned,
                        nodes: applicationOwnedNodes,
                        includeRemovableItems: includeRemovableItems,
                        selectedIDs: selectedIDs,
                        setSelected: setSelected,
                        reveal: reveal
                    )
                } else {
                    Text("没有找到可安全一并处理的私有文件；卸载只会处理 App 本体。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !readOnlyNodes.isEmpty {
                    CNDetailSection(
                        title: "保留的共享与系统项目",
                        summary: CNL10n.format("%@ 项只读，不会随卸载处理", String(describing: readOnlyNodes.count)),
                        symbol: "lock"
                    ) {
                        VStack(spacing: 0) {
                            ForEach(ApplicationDependencyOwnership.allCases.filter { $0 != .applicationOwned }, id: \.self) { ownership in
                                let nodes = graph.nodes.filter { $0.ownership == ownership }
                                if !nodes.isEmpty {
                                    DependencyOwnershipSection(
                                        ownership: ownership,
                                        nodes: nodes,
                                        includeRemovableItems: includeRemovableItems,
                                        selectedIDs: selectedIDs,
                                        setSelected: setSelected,
                                        reveal: reveal
                                    )
                                }
                            }
                        }
                    }
                }

                CNDetailSection(
                    title: "扫描说明",
                    summary: "查看归属判断与扫描记录",
                    symbol: "info.circle"
                ) {
                    Text(graph.diagnostic)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var applicationOwnedNodes: [ApplicationDependencyNode] {
        graph.nodes.filter { $0.ownership == .applicationOwned }
    }

    private var readOnlyNodes: [ApplicationDependencyNode] {
        graph.nodes.filter { $0.ownership != .applicationOwned }
    }

    private var scopeSummary: String {
        let selected = graph.separatelyRemovableNodes.filter { selectedIDs.contains($0.id) }.count
        if includeRemovableItems {
            return CNL10n.format("已选 %@/%@ 项；可逐项保留。", String(describing: selected), String(describing: graph.separatelyRemovableNodes.count))
        }
        return "已全部保留；打开后可逐项选择。"
    }
}

private struct DependencyOwnershipSection: View {
    let ownership: ApplicationDependencyOwnership
    let nodes: [ApplicationDependencyNode]
    let includeRemovableItems: Bool
    let selectedIDs: Set<String>
    let setSelected: (String, Bool) -> Void
    let reveal: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: ownershipSymbol)
                    .foregroundStyle(ownershipTint)
                Text(ownership.displayName)
                    .font(.subheadline.weight(.semibold))
                Text(CNL10n.format("%d 项", nodes.count))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if ownership != .applicationOwned {
                    StatusPill(text: "只读", symbol: "lock.fill", style: ownership == .unverified ? .warning : .neutral)
                }
            }
            .padding(.bottom, 7)

            VStack(spacing: 0) {
                ForEach(Array(nodes.enumerated()), id: \.element.id) { index, node in
                    ApplicationDependencyRow(
                        node: node,
                        includeRemovableItems: includeRemovableItems,
                        selected: selectedIDs.contains(node.id),
                        setSelected: setSelected,
                        reveal: reveal
                    )
                    if index < nodes.count - 1 { Divider().padding(.leading, 39) }
                }
            }
            .padding(.horizontal, 12)
            .background(CNTheme.surfaceSubtle.opacity(0.72), in: RoundedRectangle(cornerRadius: 11))
        }
    }

    private var ownershipSymbol: String {
        switch ownership {
        case .applicationOwned: return "app.badge.checkmark"
        case .sharedGroup: return "person.2.fill"
        case .systemManaged: return "gearshape.2.fill"
        case .unverified: return "questionmark.diamond.fill"
        }
    }

    private var ownershipTint: Color {
        switch ownership {
        case .applicationOwned: return CNTheme.success
        case .sharedGroup: return CNTheme.accent
        case .systemManaged: return .secondary
        case .unverified: return CNTheme.warning
        }
    }
}

private struct ApplicationDependencyRow: View {
    let node: ApplicationDependencyNode
    let includeRemovableItems: Bool
    let selected: Bool
    let setSelected: (String, Bool) -> Void
    let reveal: (URL) -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            if node.action == .removeAfterApplication {
                Toggle(
                    "",
                    isOn: Binding(
                        get: { includeRemovableItems && selected },
                        set: { newValue in
                            guard newValue != (includeRemovableItems && selected) else { return }
                            DispatchQueue.main.async {
                                setSelected(node.id, newValue)
                            }
                        }
                    )
                )
                .labelsHidden()
                .toggleStyle(.checkbox)
                .disabled(!includeRemovableItems)
                .accessibilityLabel(CNL10n.format("选择 %@", node.name))
            } else {
                Image(systemName: actionSymbol)
                    .foregroundStyle(actionTint)
                    .frame(width: 16)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(node.name)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    Text(node.kind.displayName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(node.evidence.first ?? "没有可展示的归属证据")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Text(displayPath(node.url.path))
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 5) {
                Text(CleanNestFormatting.bytes(node.allocatedBytes))
                    .font(.caption.weight(.semibold))
                    .monospacedMetric()
                Text(actionText)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(actionTint)
            }
            Button {
                reveal(node.url)
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.borderless)
            .help("在 Finder 中查看")
            .accessibilityLabel(CNL10n.format("在 Finder 中查看 %@", node.name))
        }
        .padding(.vertical, 10)
    }

    private var actionText: String {
        switch node.action {
        case .applicationBundle: return "先处理本体"
        case .removeAfterApplication: return includeRemovableItems && selected ? "已勾选" : "保留"
        case .includedInApplication: return "随本体"
        case .readOnly: return "只读"
        }
    }

    private var actionSymbol: String {
        switch node.action {
        case .applicationBundle: return "lock.fill"
        case .removeAfterApplication: return selected ? "checkmark.square.fill" : "square"
        case .includedInApplication: return "arrow.turn.down.right"
        case .readOnly: return "eye.fill"
        }
    }

    private var actionTint: Color {
        switch node.action {
        case .applicationBundle, .includedInApplication: return CNTheme.accent
        case .removeAfterApplication: return selected ? CNTheme.success : .secondary
        case .readOnly: return node.ownership == .unverified ? CNTheme.warning : .secondary
        }
    }
}

private struct ApplicationUninstallResultCard: View {
    let session: ApplicationUninstallSession
    let canRetry: Bool
    let reveal: () -> Void
    let retry: () -> Void

    var body: some View {
        SurfaceCard(
            title: session.failedRelatedPaths.isEmpty ? CNL10n.format("%@ 已进入废纸篓", String(describing: session.applicationName)) : CNL10n.format("%@ 已卸载，仍有未完成项", String(describing: session.applicationName)),
            symbol: session.failedRelatedPaths.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
        ) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(resultSummary)
                        .font(.subheadline)
                    if let appTrashURL = session.applicationTrashURL {
                        Text(CNL10n.format("App 恢复位置：%@", displayPath(appTrashURL.path)))
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    if let first = session.failedRelatedPaths.first {
                        Text(CNL10n.format("保持原位：%@%@", displayPath(first), session.failedRelatedPaths.count > 1 ? CNL10n.format(" 等 %d 项", session.failedRelatedPaths.count) : ""))
                            .font(.caption)
                            .foregroundStyle(CNTheme.warning)
                    }
                }
                Spacer()
                Button("在 Finder 中查看", action: reveal)
                    .cnSecondaryGlassButton(size: .small)
                    .disabled(session.applicationTrashURL == nil)
                if canRetry {
                    Button("重试未完成项", action: retry)
                        .cnPrimaryAuroraButton(size: .small)
                }
            }
        }
    }

    private var resultSummary: String {
        if session.failedRelatedPaths.isEmpty {
            return CNL10n.format("App 本体与 %@ 个所选私有项目都有可恢复位置；共享、系统管理和未证实项目没有改动。", String(describing: session.relatedTrashURLs.count))
        }
        return CNL10n.format("%@ 个私有项目已进入废纸篓，%@ 个项目仍在原位，可安全重试。", String(describing: session.relatedTrashURLs.count), String(describing: session.failedRelatedPaths.count))
    }
}

private func displayPath(_ path: String) -> String {
    CleanNestDisplayPath.abbreviatingCurrentHome(path)
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

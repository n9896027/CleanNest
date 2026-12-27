import AppKit
import SwiftUI
import CleanNestCore

@MainActor
private final class CommandPaletteKeyMonitor: ObservableObject {
    var onMoveUp: (() -> Void)?
    var onMoveDown: (() -> Void)?
    var onConfirm: (() -> Void)?
    private var monitor: Any?

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let keyWindow = NSApp.keyWindow
            let isKeyWindow = keyWindow != nil
                && event.window === keyWindow
                && keyWindow?.attachedSheet == nil
                && !QuickLookPreviewController.isPreviewPanelVisible
            let hasBlockingModifiers = !event.modifierFlags
                .intersection([.command, .option, .control, .shift])
                .isEmpty
            let hasMarkedText: Bool
            if let textView = keyWindow?.firstResponder as? NSTextView {
                hasMarkedText = textView.hasMarkedText()
            } else if let inputClient = keyWindow?.firstResponder as? NSTextInputClient {
                hasMarkedText = inputClient.hasMarkedText()
            } else {
                hasMarkedText = false
            }
            guard let action = CommandPaletteKeyPolicy.action(
                keyCode: event.keyCode,
                hasBlockingModifiers: hasBlockingModifiers,
                isKeyWindow: isKeyWindow,
                hasMarkedText: hasMarkedText
            ) else {
                return event
            }
            switch action {
            case .moveUp:
                self.onMoveUp?()
            case .moveDown:
                self.onMoveDown?()
            case .confirm:
                self.onConfirm?()
            }
            return nil
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}

struct FeatureSearchView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var searchFocused: Bool
    @StateObject private var keyMonitor = CommandPaletteKeyMonitor()
    @State private var query = ""
    @State private var selectedIndex = 0

    private var entityIndex: CommandPaletteEntityIndex {
        store.commandPaletteEntityIndex
    }

    private var results: [CommandPaletteItem] {
        CommandPaletteSearch.search(query, index: entityIndex)
    }

    var body: some View {
        let currentResults = results
        let safeIndex = CommandPaletteSelection.clamped(selectedIndex, count: currentResults.count)
        let isDark = (colorScheme == .dark)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(isDark ? CNSurfaceTokens.auroraIce(for: .dark) : CNSurfaceTokens.accent(for: .light))
                    .frame(width: 24, height: 24)
                    .background(
                        (isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.05)),
                        in: Circle()
                    )
                TextField("搜索功能页、已载入 App、模型、Agent 或系统数据…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14.5))
                    .focused($searchFocused)
                    .accessibilityLabel("搜索功能与已载入对象")
                    .onSubmit {
                        guard (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() != true else {
                            return
                        }
                        openSelected(from: currentResults)
                    }
                if !query.isEmpty {
                    Button {
                        query = ""
                        selectedIndex = 0
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                    }
                    .cnGhostPillButton(iconOnly: true, size: .mini)
                    .accessibilityLabel(CNL10n.string("清除搜索"))
                }
                Button {
                    dismiss()
                } label: {
                    CNKeycapBadge(text: "ESC")
                }
                .cnGhostPillButton(size: .mini)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("关闭")
            }
            .padding(.leading, 10)
            .padding(.trailing, 10)
            .padding(.vertical, 6)
            .cnGlassCapsule(.l2Floating, showsStroke: false, showsShadow: true)
            .overlay {
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(0.82),
                                CNSurfaceTokens.auroraIce(for: colorScheme).opacity(0.90),
                                CNSurfaceTokens.auroraIndigo(for: colorScheme).opacity(0.78)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.25
                    )
            }
            .shadow(
                color: isDark ? CNSurfaceTokens.auroraIce(for: .dark).opacity(0.18) : Color(red: 0.20, green: 0.32, blue: 0.38).cosmicWarm(Color(red: 0.380, green: 0.275, blue: 0.200)).opacity(0.12),
                radius: 12,
                y: 4
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            CNOpticalDivider()

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(currentResults.enumerated()), id: \.element.id) { index, item in
                            paletteRow(item, index: index, isSelected: index == safeIndex)
                        }

                        if currentResults.isEmpty {
                            VStack(spacing: 8) {
                                Text("没有找到相关功能或对象").font(.subheadline.weight(.semibold))
                                Text("换个关键词，或清空搜索查看全部功能。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Button("显示全部功能") {
                                    query = ""
                                    selectedIndex = 0
                                    searchFocused = true
                                }
                                .cnSecondaryGlassButton(size: .small)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(32)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                }
                .clipped()
                .onChange(of: selectedIndex) { _, newValue in
                    let clamped = CommandPaletteSelection.clamped(newValue, count: results.count)
                    if results.indices.contains(clamped) {
                        proxy.scrollTo(results[clamped].id, anchor: .center)
                    }
                }
            }

            CNOpticalDivider()

            HStack(spacing: 10) {
                Text("↑↓ 选择 · 回车打开 · 这里只导航，不执行清理或启停操作")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 8)
                if entityIndex.loadedEntityCount > 0 {
                    Text(CNL10n.format("已索引 %d 个本机对象", entityIndex.loadedEntityCount))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(CNTheme.surfaceSubtle)
        }
        .monospacedDigit()
        .cnGlassSurface(.l2Floating, cornerRadius: CNSurfaceTokens.cardRadius)
        .frame(width: 656, height: 500)
        .onChange(of: query) { _, _ in
            selectedIndex = 0
        }
        .onAppear {
            searchFocused = true
            selectedIndex = 0
            keyMonitor.onMoveUp = {
                selectedIndex = CommandPaletteSelection.move(
                    current: selectedIndex,
                    delta: -1,
                    count: results.count
                )
            }
            keyMonitor.onMoveDown = {
                selectedIndex = CommandPaletteSelection.move(
                    current: selectedIndex,
                    delta: 1,
                    count: results.count
                )
            }
            keyMonitor.onConfirm = {
                openSelected(from: results)
            }
            keyMonitor.start()
        }
        .onDisappear {
            keyMonitor.stop()
        }
    }

    private func paletteRow(_ item: CommandPaletteItem, index: Int, isSelected: Bool) -> some View {
        let titleText = displayTitle(for: item)
        let subtitleText = displaySubtitle(for: item)
        return Button {
            open(item)
        } label: {
            HStack(spacing: 11) {
                Image(systemName: item.symbol)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? CNTheme.accent : Color.secondary)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(titleText)
                            .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if item.kind != .featurePage {
                            Text(CNL10n.string(item.kind.displayName))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(CNTheme.surfaceSubtle, in: Capsule())
                        }
                    }
                    Text(subtitleText)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                if let badge = item.trailingBadge {
                    Text(CNL10n.string(badge))
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(badge == "Pro" ? CNTheme.accent : .secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            (badge == "Pro" ? CNTheme.accent.opacity(0.12) : CNTheme.surfaceSubtle),
                            in: Capsule()
                        )
                }
                Image(systemName: "return")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isSelected ? CNTheme.accent : Color(nsColor: .quaternaryLabelColor))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? CNTheme.accent.opacity(0.09) : Color.clear,
                in: RoundedRectangle(cornerRadius: 7.5, style: .continuous)
            )
            .overlay(alignment: .leading) {
                if isSelected {
                    Capsule()
                        .fill(CNTheme.accent)
                        .frame(width: 2.5, height: 18)
                        .offset(x: 2)
                }
            }
            .contentShape(Rectangle())
        }
        .id(item.id)
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering { selectedIndex = index }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityLabel(titleText)
        .accessibilityHint(subtitleText)
    }

    private func displayTitle(for item: CommandPaletteItem) -> String {
        item.kind == .featurePage ? CNL10n.string(item.title) : item.title
    }

    private func displaySubtitle(for item: CommandPaletteItem) -> String {
        item.kind == .featurePage ? CNL10n.string(item.subtitle) : item.subtitle
    }

    private func openSelected(from currentResults: [CommandPaletteItem]) {
        guard !currentResults.isEmpty else { return }
        let safeIndex = CommandPaletteSelection.clamped(selectedIndex, count: currentResults.count)
        open(currentResults[safeIndex])
    }

    /// Strictly read-only navigation: never deletes, trashes, uninstalls, or starts/stops services.
    private func open(_ item: CommandPaletteItem) {
        switch item.target {
        case .exactRoute(let route):
            applyExactRoute(route)
        case .featurePage(let pageRaw, let settingsSection):
            guard let page = SidebarItem(rawValue: pageRaw) else { return }
            if let settingsSection {
                store.openSettings(settingsSection)
            } else {
                store.selection = page
            }
        case .installedApplication(let applicationID):
            store.selection = .applications
            if let app = store.applications.first(where: { $0.id == applicationID }) {
                Task { await store.chooseApplication(app) }
            }
        case .localModelEntry(_, let displayName):
            store.requestedLocalModelSearchQuery = displayName
            store.selection = .models
        case .detectedAgent(let provider):
            store.navigateToAgentWorkspaceDetail(provider)
        case .systemDataCategory(_, let queryText):
            store.requestedSystemDataQuery = queryText
            store.requestedShowSystemDataSheet = true
            store.selection = .analyze
        }
        dismiss()
    }

    private func applyExactRoute(_ route: NavigationRoute) {
        if case .scrollAnchor(let anchor) = route.focus {
            store.requestedSnapshotScrollTarget = anchor
        }
        switch route.segment {
        case .pro(let proSegment):
            store.openProCockpit(section: ProCockpitSection(workbenchSegment: proSegment))
        case .cleanup(let cleanupSegment):
            store.openCleanupSpace(mode: cleanupSegment)
        case .developerTools(let devSegment):
            store.openDeveloperTools(mode: devSegment)
        case .processesAndPorts(let ppSegment):
            store.openProcessesAndPorts(mode: ppSegment)
        case .healthAndRepair(let hrSegment):
            store.openHealthAndRepair(mode: hrSegment)
        case .disk(.systemData):
            store.requestedShowSystemDataSheet = true
            store.selection = .analyze
        case .settings(let targetSettings):
            store.openSettings(targetSettings.legacySettingsSection)
        default:
            store.selection = SidebarItem(surface: NavigationRouteResolver.legacySurface(for: route))
        }
    }
}

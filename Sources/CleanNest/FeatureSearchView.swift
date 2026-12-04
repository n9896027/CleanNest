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
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(CNTheme.accent)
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
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    dismiss()
                } label: {
                    CNKeycapBadge(text: "ESC")
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("关闭")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(CNTheme.surfaceElevated)

            Rectangle().fill(CNTheme.divider).frame(height: 0.75)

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
                                .controlSize(.small)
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

            Rectangle().fill(CNTheme.divider).frame(height: 0.75)

            HStack(spacing: 10) {
                Text("↑↓ 选择 · 回车打开 · 这里只导航，不执行清理或启停操作")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 8)
                if entityIndex.loadedEntityCount > 0 {
                    Text(CNL10n.format("已索引功能页与 %d 个已载入对象（应用、模型、Agent、系统数据）", entityIndex.loadedEntityCount))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(CNTheme.surfaceSubtle)
        }
        .background(CNTheme.stage)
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
                    Text(badge)
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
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
        case .featurePage(let pageRaw, let settingsSection):
            guard let page = SidebarItem(rawValue: pageRaw) else { return }
            if let settingsSection {
                store.openSettings(settingsSection)
            } else {
                if item.id == "feature:space-advisor" {
                    store.requestedSystemStatusSection = "省空间推荐"
                }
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
}

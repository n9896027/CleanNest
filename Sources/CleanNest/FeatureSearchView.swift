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
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("命令面板").font(.title2.weight(.semibold))
                    if entityIndex.loadedEntityCount > 0 {
                        Text(CNL10n.format("已索引功能页与 %d 个已载入对象（应用、模型、Agent、系统数据）", entityIndex.loadedEntityCount))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("搜索功能页；进入应用、模型、Agent 或系统数据后也将即时支持搜索")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }

            TextField("搜索功能页、已载入 App、模型、Agent 或系统数据…", text: $query)
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .focused($searchFocused)
                .accessibilityLabel("搜索功能与已载入对象")
                .onSubmit {
                    guard (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() != true else {
                        return
                    }
                    openSelected(from: currentResults)
                }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(Array(currentResults.enumerated()), id: \.element.id) { index, item in
                            let isSelected = index == safeIndex
                            Button {
                                open(item)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: item.symbol)
                                        .foregroundStyle(isSelected ? CNTheme.accent : .secondary)
                                        .frame(width: 24)
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(displayTitle(for: item))
                                                .font(.headline)
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            if item.kind != .featurePage {
                                                Text(CNL10n.string(item.kind.displayName))
                                                    .font(.caption2.weight(.medium))
                                                    .foregroundStyle(.secondary)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(Color.secondary.opacity(0.12), in: Capsule())
                                            }
                                        }
                                        Text(displaySubtitle(for: item))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer(minLength: 8)
                                    if let badge = item.trailingBadge {
                                        Text(badge)
                                            .font(.caption.weight(.medium))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                    Image(systemName: "arrow.right")
                                        .font(.caption)
                                        .foregroundStyle(isSelected ? CNTheme.accent : .secondary)
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 9)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    isSelected ? CNTheme.accent.opacity(0.14) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .stroke(isSelected ? CNTheme.accent.opacity(0.35) : Color.clear, lineWidth: 0.8)
                                )
                                .contentShape(Rectangle())
                            }
                            .id(item.id)
                            .buttonStyle(.plain)
                            .onHover { hovering in
                                if hovering { selectedIndex = index }
                            }
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                            .accessibilityLabel(displayTitle(for: item))
                            .accessibilityHint(displaySubtitle(for: item))
                        }

                        if currentResults.isEmpty {
                            VStack(spacing: 10) {
                                Text("没有找到相关功能或对象").font(.headline)
                                Text("换个关键词，或清空搜索查看全部功能。").foregroundStyle(.secondary)
                                Button("显示全部功能") {
                                    query = ""
                                    selectedIndex = 0
                                    searchFocused = true
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(30)
                        }
                    }
                }
                .onChange(of: selectedIndex) { _, newValue in
                    let clamped = CommandPaletteSelection.clamped(newValue, count: results.count)
                    if results.indices.contains(clamped) {
                        proxy.scrollTo(results[clamped].id, anchor: .center)
                    }
                }
            }

            Text("↑↓ 选择 · 回车打开 · 这里只导航，不执行清理或启停操作")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 620, height: 560)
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

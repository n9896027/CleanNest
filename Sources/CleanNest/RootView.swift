import AppKit
import SwiftUI
import CleanNestCore

struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @State private var showingFeatureSearch = false
    @State private var navigation = PageNavigationHistory(initial: SidebarItem.overview.rawValue)

    private var activeSelection: SidebarItem {
        store.selection ?? .overview
    }

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 206, ideal: 228, max: 266)
        } detail: {
            ZStack {
                AppCanvas()
                VStack(spacing: 0) {
                    WorkspaceDetailContainerView(activeItem: activeSelection)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    OperationBanner()
                }
            }
        }
        .tint(CNTheme.accent)
        .navigationSplitViewStyle(.balanced)
        .background(CNWindowChromeConfigurator())
        .background { workspaceKeyboardShortcuts }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    if let page = navigation.back(), let item = SidebarItem(rawValue: page) {
                        store.selection = item
                    }
                } label: { Label("返回", systemImage: "chevron.left") }
                .disabled(!navigation.canGoBack).help("返回上一栏目")
                .keyboardShortcut("[", modifiers: .command)
                Button {
                    if let page = navigation.forward(), let item = SidebarItem(rawValue: page) {
                        store.selection = item
                    }
                } label: { Label("前进", systemImage: "chevron.right") }
                .disabled(!navigation.canGoForward).help("前进到下一栏目")
                .keyboardShortcut("]", modifiers: .command)
            }
            ToolbarItem(placement: .primaryAction) {
                Button { showingFeatureSearch = true } label: {
                    Label("查找功能", systemImage: "magnifyingglass")
                }
                .keyboardShortcut("k", modifiers: .command)
                .help("命令面板与快速跳转（⌘K）")
            }
        }
        .onAppear {
            let initial = activeSelection
            store.recordWorkspaceSubItem(initial)
            navigation.visit(initial.rawValue)
        }
        .onChange(of: store.selection) { _, value in
            let next = value ?? .overview
            store.recordWorkspaceSubItem(next)
            navigation.visit(next.rawValue)
        }
        .sheet(isPresented: $showingFeatureSearch) { FeatureSearchView().environmentObject(store) }
        .sheet(isPresented: $store.showingTechnicalDetail) {
            TechnicalDetailSheet(detail: store.lastTechnicalDetail)
        }
        .sheet(isPresented: $store.showingUpdateChecker) {
            UpdateCheckView()
                .environmentObject(store)
        }
        .task(id: activeSelection) {
            await store.activatePage(activeSelection)
        }
    }

    private var workspaceKeyboardShortcuts: some View {
        ZStack {
            ForEach(Array(PrimaryWorkspace.primaryWorkspaces.enumerated()), id: \.element.id) { index, workspace in
                let digit = Character(String(index + 1))
                Button(workspace.displayName) {
                    store.selectWorkspace(workspace)
                }
                .keyboardShortcut(KeyEquivalent(digit), modifiers: .command)
            }
            Button(PrimaryWorkspace.settings.displayName) {
                store.selectWorkspace(.settings)
            }
            .keyboardShortcut(",", modifiers: .command)
        }
        .frame(width: 0, height: 0)
        .opacity(0.001)
        .accessibilityHidden(true)
    }
}

private struct SidebarView: View {
    @EnvironmentObject private var store: AppStore
    @State private var hoveredWorkspace: PrimaryWorkspace?

    private var activeWorkspace: PrimaryWorkspace {
        (store.selection ?? .overview).workspace
    }

    var body: some View {
        VStack(spacing: 0) {
            brand

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    Text(CNL10n.string("工作台").uppercased())
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 11)
                        .padding(.bottom, 2)

                    ForEach(PrimaryWorkspace.primaryWorkspaces) { workspace in
                        workspaceRow(workspace)
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 10)
            }

            Divider()
                .opacity(0.45)
                .padding(.horizontal, 14)

            VStack(spacing: 4) {
                workspaceRow(.settings)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)

            appFooter
        }
        .background {
            ZStack {
                CNVisualEffectBackground(material: .sidebar, blendingMode: .behindWindow)
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.055),
                        CNTheme.accent.opacity(0.025),
                        Color.black.opacity(0.035)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            .ignoresSafeArea()
        }
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(width: 0.5)
        }
    }

    private var brand: some View {
        HStack(spacing: 11) {
            CNNestMark(size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text("CleanNest")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                Text("本地 Mac 管家")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 15)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    private func workspaceBadge(for workspace: PrimaryWorkspace) -> (text: String, tint: Color)? {
        switch workspace {
        case .runtime:
            let orphans = store.agentProcessTopology.orphanCount
            if orphans > 0 {
                return ("\(orphans)", CNTheme.warning)
            }
            return nil
        case .health:
            if store.systemAlertEvents.contains(where: \.isActive) {
                return ("!", CNTheme.warning)
            }
            return nil
        default:
            return nil
        }
    }

    private func workspaceRow(_ workspace: PrimaryWorkspace) -> some View {
        let isSelected = activeWorkspace == workspace
        let badge = workspaceBadge(for: workspace)
        return Button {
            store.selectWorkspace(workspace)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: workspace.symbol)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? CNTheme.accent : .secondary)
                    .frame(width: 28, height: 28)
                    .background(
                        isSelected ? CNTheme.accent.opacity(0.13) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                VStack(alignment: .leading, spacing: 1) {
                    Text(workspace.displayName)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                        .lineLimit(1)
                    if workspace != .settings {
                        Text(workspace.subtitle)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if let badge {
                    Text(badge.text)
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(badge.tint)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(badge.tint.opacity(0.14), in: Capsule())
                } else if !workspace.shortcutHintText.isEmpty {
                    Text(workspace.shortcutHintText)
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(.quaternary)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: workspace == .settings ? 36 : 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(.ultraThinMaterial)
                .opacity(isSelected ? 1 : (hoveredWorkspace == workspace ? 0.52 : 0))
            if isSelected {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [CNTheme.accent.opacity(0.18), CNTheme.cyan.opacity(0.055)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
            }
        }
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(Color.white.opacity(0.085), lineWidth: 0.65)
            }
        }
        .overlay(alignment: .leading) {
            if isSelected {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [CNTheme.cyan, CNTheme.accent],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 3, height: 22)
                    .shadow(color: CNTheme.accent.opacity(0.5), radius: 4)
                    .offset(x: -2)
            }
        }
        .onHover { hovering in
            hoveredWorkspace = hovering ? workspace : (hoveredWorkspace == workspace ? nil : hoveredWorkspace)
        }
        .help(
            workspace.shortcutNumber.map { CNL10n.format("%@（⌘%d）", workspace.displayName, $0) }
                ?? (workspace == .settings ? CNL10n.format("%@（⌘,）", workspace.displayName) : workspace.displayName)
        )
        .accessibilityLabel(workspace.displayName)
        .accessibilityValue(isSelected ? CNL10n.string("已选中") : "")
    }

    private var appFooter: some View {
        Button {
            store.selectWorkspace(.settings)
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                Text(AppMetadata.compactDisplayVersion)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .layoutPriority(1)

                HStack(spacing: 8) {
                    Circle()
                        .fill(CNTheme.success)
                        .frame(width: 7, height: 7)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(store.builtInEngineStatusText)
                            .font(.caption.weight(.medium))
                        Text(store.builtInEngineDetailText)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                LinearGradient(
                    colors: [Color.white.opacity(0.045), CNTheme.accent.opacity(0.025)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .overlay(alignment: .top) {
            LinearGradient(
                colors: [Color.clear, Color.white.opacity(0.11), Color.clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(height: 0.7)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(CNL10n.format("%@，%@，%@", String(describing: AppMetadata.displayVersion), String(describing: store.builtInEngineStatusText), String(describing: store.builtInEngineDetailText)))
    }
}

private struct TechnicalDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("诊断详情").font(.title2.weight(.semibold))
                    Text("这些信息只来自本机，可复制后用于排查问题。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }

            ScrollView {
                Text(detail.isEmpty ? "没有额外诊断信息。" : detail)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 9))

            HStack {
                Spacer()
                Button("复制") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(detail, forType: .string)
                }
            }
        }
        .padding(22)
        .frame(width: 620, height: 420)
    }
}

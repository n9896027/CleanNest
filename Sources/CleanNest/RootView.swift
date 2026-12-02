import AppKit
import SwiftUI
import CleanNestCore

struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @State private var showingFeatureSearch = (ProcessInfo.processInfo.environment["CLEANNEST_SNAPSHOT_PALETTE"] == "1")
    @State private var navigation = PageNavigationHistory(initial: SidebarItem.overview.rawValue)

    private var activeSelection: SidebarItem {
        store.selection ?? .overview
    }

    var body: some View {
        NavigationSplitView {
            SidebarView(onOpenSearch: { showingFeatureSearch = true })
                .navigationSplitViewColumnWidth(min: 204, ideal: 222, max: 256)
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
        .tint(CNTheme.accentStrong)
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
    let onOpenSearch: () -> Void

    private var activeWorkspace: PrimaryWorkspace {
        (store.selection ?? .overview).workspace
    }

    var body: some View {
        VStack(spacing: 0) {
            brand

            quickJumpTrigger
                .padding(.horizontal, 12)
                .padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    Text(CNL10n.string("工作台").uppercased())
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.7)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 4)

                    ForEach(PrimaryWorkspace.primaryWorkspaces) { workspace in
                        workspaceRow(workspace)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
            }

            Rectangle()
                .fill(CNTheme.divider)
                .frame(height: 0.75)
                .padding(.horizontal, 12)

            VStack(spacing: 3) {
                workspaceRow(.settings)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            appFooter
        }
        .background {
            CNVisualEffectBackground(material: .sidebar, blendingMode: .behindWindow)
                .ignoresSafeArea()
        }
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(CNTheme.hairline)
                .frame(width: 0.75)
        }
    }

    private var brand: some View {
        HStack(spacing: 10) {
            CNNestMark(size: 30, castsShadow: false)
            VStack(alignment: .leading, spacing: 1) {
                Text("CleanNest")
                    .font(.system(size: 14.5, weight: .semibold))
                    .tracking(-0.25)
                Text("本地 Mac 管家")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    private var quickJumpTrigger: some View {
        Button(action: onOpenSearch) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(CNL10n.string("查找功能"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                CNKeycapBadge(text: "⌘K")
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .strokeBorder(CNTheme.hairline, lineWidth: 0.65)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("命令面板与快速跳转（⌘K）")
        .accessibilityLabel(CNL10n.string("查找功能"))
    }

    private func workspaceBadge(for workspace: PrimaryWorkspace) -> (text: String, tint: Color)? {
        switch workspace {
        case .runtime:
            let orphans = store.effectiveOrphanMCPCount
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
        let isHovered = hoveredWorkspace == workspace
        let badge = workspaceBadge(for: workspace)
        return Button {
            store.selectWorkspace(workspace)
        } label: {
            HStack(spacing: 9) {
                Image(systemName: workspace.symbol)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? CNTheme.accent : .secondary)
                    .frame(width: 20, alignment: .center)

                Text(workspace.displayName)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let badge {
                    Text(badge.text)
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(badge.tint)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(badge.tint.opacity(0.14), in: Capsule())
                } else if !workspace.shortcutHintText.isEmpty {
                    Text(workspace.shortcutHintText)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.quaternary)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 33)
            .contentShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .fill(CNTheme.surfaceElevated)
                    .shadow(color: Color.black.opacity(0.06), radius: 2, y: 1)
            } else if isHovered {
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .fill(CNTheme.rowHover)
            }
        }
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .strokeBorder(CNTheme.hairline, lineWidth: 0.65)
            }
        }
        .overlay(alignment: .leading) {
            if isSelected {
                Capsule()
                    .fill(CNTheme.accent)
                    .frame(width: 2.5, height: 15)
                    .offset(x: 1)
            }
        }
        .onHover { hovering in
            hoveredWorkspace = hovering ? workspace : (hoveredWorkspace == workspace ? nil : hoveredWorkspace)
        }
        .help(
            workspace.shortcutNumber.map { CNL10n.format("%@ · %@（⌘%d）", workspace.displayName, workspace.subtitle, $0) }
                ?? (workspace == .settings ? CNL10n.format("%@（⌘,）", workspace.displayName) : workspace.displayName)
        )
        .accessibilityLabel(workspace.displayName)
        .accessibilityValue(isSelected ? CNL10n.string("已选中") : "")
    }

    private var appFooter: some View {
        Button {
            store.selectWorkspace(.settings)
        } label: {
            HStack(spacing: 7) {
                Circle()
                    .fill(CNTheme.success)
                    .frame(width: 6, height: 6)
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.builtInEngineStatusText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(AppMetadata.compactDisplayVersion)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.quaternary)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(CNTheme.divider)
                .frame(height: 0.75)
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
                    Text("诊断详情").font(.title3.weight(.semibold))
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
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(CNTheme.hairline, lineWidth: 0.65)
            )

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

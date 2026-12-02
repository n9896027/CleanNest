import AppKit
import SwiftUI
import CleanNestCore

struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var showingFeatureSearch = (ProcessInfo.processInfo.environment["CLEANNEST_SNAPSHOT_PALETTE"] == "1")
    @State private var navigation = PageNavigationHistory(initial: SidebarItem.overview.rawValue)

    private var activeSelection: SidebarItem {
        store.selection ?? .overview
    }

    var body: some View {
        ZStack {
            CNShellBackdrop()

            HStack(spacing: 0) {
                SidebarView(onOpenSearch: { showingFeatureSearch = true })
                    .frame(width: 226)

                ZStack(alignment: .bottom) {
                    AppCanvas()

                    WorkspaceDetailContainerView(activeItem: activeSelection)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    OperationBanner()
                }
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(CNTheme.hairline, lineWidth: 0.75)
                )
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.045),
                    radius: 10,
                    y: 2
                )
                .padding(.top, 10)
                .padding(.bottom, 10)
                .padding(.trailing, 10)
            }
        }
        .tint(CNTheme.accent)
        .preferredColorScheme(store.appearancePreference.preferredColorScheme)
        .background(CNWindowChromeConfigurator(appearanceOverride: store.appearancePreference.nsAppearance))
        .background { workspaceKeyboardShortcuts }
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
        .sheet(isPresented: $showingFeatureSearch) {
            FeatureSearchView()
                .environmentObject(store)
                .preferredColorScheme(store.appearancePreference.preferredColorScheme)
        }
        .sheet(isPresented: $store.showingTechnicalDetail) {
            TechnicalDetailSheet(detail: store.lastTechnicalDetail)
                .preferredColorScheme(store.appearancePreference.preferredColorScheme)
        }
        .sheet(isPresented: $store.showingUpdateChecker) {
            UpdateCheckView()
                .environmentObject(store)
                .preferredColorScheme(store.appearancePreference.preferredColorScheme)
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
            Button("查找功能") {
                showingFeatureSearch = true
            }
            .keyboardShortcut("k", modifiers: .command)
            Button("返回") {
                if let page = navigation.back(), let item = SidebarItem(rawValue: page) {
                    store.selection = item
                }
            }
            .disabled(!navigation.canGoBack)
            .keyboardShortcut("[", modifiers: .command)
            Button("前进") {
                if let page = navigation.forward(), let item = SidebarItem(rawValue: page) {
                    store.selection = item
                }
            }
            .disabled(!navigation.canGoForward)
            .keyboardShortcut("]", modifiers: .command)
        }
        .frame(width: 0, height: 0)
        .opacity(0.001)
        .accessibilityHidden(true)
    }
}

private struct SidebarView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var hoveredWorkspace: PrimaryWorkspace?
    let onOpenSearch: () -> Void

    private var activeWorkspace: PrimaryWorkspace {
        (store.selection ?? .overview).workspace
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brand
                .padding(.top, 38)
                .padding(.horizontal, 18)
                .padding(.bottom, 16)

            VStack(alignment: .leading, spacing: 3.5) {
                ForEach(PrimaryWorkspace.primaryWorkspaces) { workspace in
                    workspaceRow(workspace)
                }
            }
            .padding(.horizontal, 13)

            Spacer(minLength: 16)

            sidebarBottomBar
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
        }
    }

    private var brand: some View {
        HStack(spacing: 10) {
            CNNestMark(size: 30, castsShadow: false)
            Text("CleanNest")
                .font(.system(size: 15, weight: .semibold))
                .tracking(-0.25)
                .foregroundStyle(.primary)
            Spacer(minLength: 4)
            Button(action: onOpenSearch) {
                Text("⌘K")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .cnLiquidGlassCapsule(interactive: true)
            }
            .buttonStyle(.plain)
            .help("命令面板与快速跳转（⌘K）")
            .accessibilityLabel(CNL10n.string("查找功能"))
        }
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
            withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                store.selectWorkspace(workspace)
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: workspace.symbol)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? CNTheme.accent : Color.secondary)
                    .frame(width: 20, alignment: .center)

                Text(workspace.displayName)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let badge {
                    Text(badge.text)
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(badge.tint)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(badge.tint.opacity(0.14), in: Capsule())
                }
            }
            .padding(.horizontal, 11)
            .frame(height: 36)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(CNTheme.glassActiveFill)
                    .shadow(
                        color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.06),
                        radius: 6,
                        y: 2
                    )
            } else if isHovered {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(CNTheme.rowHover)
            }
        }
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [CNTheme.glassRimTop, CNTheme.accent.opacity(colorScheme == .dark ? 0.28 : 0.18)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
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

    private var sidebarBottomBar: some View {
        HStack(spacing: 8) {
            Button {
                store.selectWorkspace(.settings)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: activeWorkspace == .settings ? "gearshape.fill" : "gearshape")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(activeWorkspace == .settings ? CNTheme.accent : .secondary)
                    Text(PrimaryWorkspace.settings.displayName)
                        .font(.system(size: 12.5, weight: activeWorkspace == .settings ? .semibold : .regular))
                        .foregroundStyle(activeWorkspace == .settings ? .primary : .secondary)
                }
                .padding(.vertical, 5)
                .padding(.horizontal, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(PrimaryWorkspace.settings.displayName)

            Spacer(minLength: 4)

            Button {
                let next: AppAppearancePreference
                switch store.appearancePreference {
                case .light: next = .dark
                case .dark: next = .system
                case .system: next = .light
                }
                store.setAppearancePreference(next)
            } label: {
                Image(systemName: appearanceSymbol)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .cnLiquidGlassCapsule(interactive: true)
            }
            .buttonStyle(.plain)
            .help(CNL10n.string(store.appearancePreference.displayName))
            .accessibilityLabel(CNL10n.string(store.appearancePreference.displayName))

            Text(AppMetadata.shortVersion.map { "v\($0)" } ?? "dev")
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(.tertiary)
        }
    }

    private var appearanceSymbol: String {
        switch store.appearancePreference {
        case .light: return "sun.max"
        case .dark: return "moon"
        case .system: return "circle.lefthalf.filled"
        }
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
                    .cnGlassButton(prominent: true)
                    .keyboardShortcut(.defaultAction)
            }

            ScrollView {
                Text(detail.isEmpty ? "没有额外诊断信息。" : detail)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 11))
            .overlay(
                RoundedRectangle(cornerRadius: 11)
                    .strokeBorder(CNTheme.hairline, lineWidth: 0.65)
            )

            HStack {
                Spacer()
                Button("复制") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(detail, forType: .string)
                }
                .cnGlassButton()
            }
        }
        .padding(22)
        .background(CNTheme.stage)
        .frame(width: 620, height: 420)
    }
}

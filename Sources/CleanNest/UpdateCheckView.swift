import SwiftUI
import CleanNestCore

struct UpdateCheckView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    var onClose: (() -> Void)? = nil

    private var isDark: Bool { colorScheme == .dark }

    // Warm Titanium Gold + Obsidian palette (strictly zero purple/indigo cast).
    private var titaniumAccent: Color {
        isDark
            ? Color(red: 0.898, green: 0.725, blue: 0.412) // #E5B969 Warm Titanium Gold
            : Color(red: 0.584, green: 0.384, blue: 0.125) // #956220 Brushed Bronze Gold
    }

    private var primaryButtonForeground: Color {
        isDark
            ? Color(red: 0.075, green: 0.071, blue: 0.063) // #131210 Obsidian Ink
            : Color(red: 0.996, green: 0.992, blue: 0.984) // #FEFDFA Porcelain White
    }

    private var neutralCardFill: Color {
        isDark
            ? Color(red: 0.114, green: 0.108, blue: 0.098) // #1D1B19 Neutral Obsidian Card
            : Color(red: 0.992, green: 0.988, blue: 0.980) // #FDFCFA Warm Porcelain Card
    }

    private var neutralCardBorder: Color {
        isDark
            ? Color.white.opacity(0.10)
            : Color(red: 0.420, green: 0.388, blue: 0.349).opacity(0.16)
    }

    private var successAccent: Color {
        isDark
            ? Color(red: 0.345, green: 0.784, blue: 0.545) // #58C88B Restrained Jade
            : Color(red: 0.141, green: 0.510, blue: 0.325) // #248253 Deep Jade
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection
                .padding(.bottom, 18)

            if case .updateAvailable(let currentVersion, let release) = store.appUpdateState {
                versionTransitionStrip(currentVersion: currentVersion, release: release)
                    .padding(.bottom, 14)
            }

            if let notice = store.appUpdateNotice {
                Label(notice, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(CNTheme.warning)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 12)
            }

            if let release = store.appUpdateState.release,
               shouldShowReleaseNotes {
                releaseHighlightsPanel(release: release)
                    .padding(.bottom, 14)
            }

            if case .updateAvailable(_, let release) = store.appUpdateState,
               release.installerPackage != nil {
                downloadStatusPanel
                    .padding(.bottom, 14)
            }

            Spacer(minLength: 10)

            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "checkmark.shield")
                    .foregroundStyle(titaniumAccent)
                Text("仅拉取公开版本清单，不会自动下载或静默安装；确认更新后核对 SHA-256、Developer ID Installer 签名与 Gatekeeper 评估。")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.bottom, 14)

            Divider()
                .padding(.horizontal, -24)

            footerActions
                .padding(.top, 14)
        }
        .padding(.horizontal, 24)
        .padding(.top, 26)
        .padding(.bottom, 20)
        .frame(width: 580)
        .frame(minHeight: 380)
        .background(isDark ? Color(red: 0.075, green: 0.071, blue: 0.063) : CNTheme.canvas)
    }

    private func closeWindow() {
        if let onClose {
            onClose()
        } else {
            store.showingUpdateChecker = false
            dismiss()
        }
    }

    private var headerSection: some View {
        HStack(alignment: .top, spacing: 14) {
            statusIcon
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .center, spacing: 8) {
                    Text(statusTitle)
                        .font(.system(size: 19, weight: .semibold))
                        .tracking(-0.3)
                    Spacer(minLength: 8)
                    Button {
                        closeWindow()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 17))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(CNL10n.string("关闭"))
                }
                Text(statusDetail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func versionTransitionStrip(currentVersion: String, release: GitHubReleaseInfo) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("当前版本")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(formattedVersion(currentVersion))
                    .font(.system(size: 14, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Image(systemName: "arrow.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(titaniumAccent)
                .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 2) {
                Text("最新版本")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(titaniumAccent)
                Text(release.updateDisplayVersion)
                    .font(.system(size: 14, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.primary)
            }

            Spacer(minLength: 8)

            if let package = release.installerPackage {
                HStack(spacing: 5) {
                    Image(systemName: "shippingbox.fill")
                        .font(.caption2)
                        .foregroundStyle(titaniumAccent)
                    Text(CleanNestFormatting.bytes(package.byteCount))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary.opacity(0.85))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(titaniumAccent.opacity(isDark ? 0.16 : 0.11), in: Capsule())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(neutralCardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(titaniumAccent.opacity(isDark ? 0.34 : 0.26), lineWidth: 1)
        )
    }

    private func releaseHighlightsPanel(release: GitHubReleaseInfo) -> some View {
        let items = Self.formattedReleaseHighlights(from: release.notes)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("核心更新亮点")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if let publishedAt = release.publishedAt {
                    Text(publishedAt.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if items.isEmpty {
                        Text("包含体验改进、安全加固与稳定性修复，建议更新至最新正式版本。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, line in
                            if line.isHeading {
                                Text(line.text)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .padding(.top, 2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else if line.isBullet {
                                HStack(alignment: .top, spacing: 7) {
                                    Circle()
                                        .fill(titaniumAccent)
                                        .frame(width: 4.5, height: 4.5)
                                        .padding(.top, 5)
                                    Text(line.text)
                                        .font(.caption)
                                        .foregroundStyle(.primary)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            } else {
                                Text(line.text)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
                .textSelection(.enabled)
                .padding(.trailing, 4)
            }
            .frame(minHeight: 96, maxHeight: 170)
        }
        .padding(14)
        .background(neutralCardFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(neutralCardBorder, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var statusIcon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(statusTint.opacity(isDark ? 0.18 : 0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(statusTint.opacity(0.28), lineWidth: 1)
                )
            if store.appUpdateState.isChecking {
                StaticBusyIndicator()
                    .controlSize(.small)
            } else {
                Image(systemName: statusSymbol)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(statusTint)
            }
        }
        .frame(width: 48, height: 48)
    }

    @ViewBuilder
    private var downloadStatusPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch store.appUpdateDownloadState {
            case .idle:
                Label("官方 PKG 安装包已就绪。点击“立即更新”后开始下载并校验。", systemImage: "shippingbox")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            case .downloading(let package):
                HStack(spacing: 10) {
                    StaticBusyIndicator().controlSize(.small)
                    Text(CNL10n.format(
                        "正在下载官方安装包（%@）…",
                        CleanNestFormatting.bytes(package.byteCount)
                    ))
                    .fixedSize(horizontal: false, vertical: true)
                }
            case .verifying:
                HStack(spacing: 10) {
                    StaticBusyIndicator().controlSize(.small)
                    Text("正在校验 SHA-256、Developer ID Installer 签名与 Gatekeeper 系统评估…")
                        .fixedSize(horizontal: false, vertical: true)
                }
            case .readyToInstall:
                Label("摘要、Developer ID Installer 签名及 Gatekeeper 评估已通过。点击“退出并打开安装器”后将打开安装器并自动退出当前 CleanNest。", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(successAccent)
                    .fixedSize(horizontal: false, vertical: true)
            case .installerOpened:
                Label("macOS 安装器已打开，当前 CleanNest 即将自动退出，请在安装器中完成确认。", systemImage: "arrow.up.forward.app.fill")
                    .foregroundStyle(titaniumAccent)
                    .fixedSize(horizontal: false, vertical: true)
            case .failed(let message, _, _):
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(CNTheme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(neutralCardFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(neutralCardBorder, lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var footerActions: some View {
        if case .updateAvailable(_, let release) = store.appUpdateState {
            HStack(spacing: 8) {
                Button("跳过此版本") {
                    store.skipAvailableUpdateVersion()
                }
                .disabled(store.appUpdateDownloadState.isBusy)

                Button("稍后提醒") {
                    store.remindLaterForAvailableUpdate()
                }
                .disabled(store.appUpdateDownloadState.isBusy)

                Spacer(minLength: 8)

                if release.installerPackage != nil {
                    Button("发布页") {
                        store.openLatestCleanNestRelease()
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    primaryUpdateAction
                } else {
                    Button("官网下载页") {
                        store.openOfficialDownloadPage()
                    }
                    Button("打开 GitHub 下载") {
                        store.openLatestCleanNestRelease()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(CNTheme.accentStrong)
                    .keyboardShortcut(.defaultAction)
                }
            }
        } else {
            HStack(spacing: 10) {
                if !store.appUpdateState.isChecking {
                    Button("重新检查") {
                        Task { await store.checkForUpdates() }
                    }
                    .disabled(store.appUpdateDownloadState.isBusy)
                }
                Spacer()
                Button("官网下载页") {
                    store.openOfficialDownloadPage()
                }
                if showsGitHubButton {
                    Button(gitHubButtonTitle) {
                        store.openLatestCleanNestRelease()
                    }
                }
                Button("完成") {
                    closeWindow()
                }
                .buttonStyle(.borderedProminent)
                .tint(CNTheme.accentStrong)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func prominentTitaniumButton(_ title: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(CNL10n.string(title))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(primaryButtonForeground)
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(titaniumAccent.opacity(disabled ? 0.55 : 1.0))
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityLabel(CNL10n.string(title))
    }

    @ViewBuilder
    private var primaryUpdateAction: some View {
        switch store.appUpdateDownloadState {
        case .idle:
            prominentTitaniumButton("立即更新") {
                store.downloadAndPrepareUpdate()
            }
            .keyboardShortcut(.defaultAction)
        case .failed(_, _, let packageURL):
            if packageURL != nil {
                prominentTitaniumButton("重试打开安装器") {
                    store.openDownloadedUpdateInstaller()
                }
                .keyboardShortcut(.defaultAction)
            } else {
                prominentTitaniumButton("重新下载并校验") {
                    store.downloadAndPrepareUpdate()
                }
                .keyboardShortcut(.defaultAction)
            }
        case .downloading:
            prominentTitaniumButton("正在下载…", disabled: true) { }
        case .verifying:
            prominentTitaniumButton("正在校验…", disabled: true) { }
        case .readyToInstall:
            prominentTitaniumButton("退出并打开安装器") {
                store.openDownloadedUpdateInstaller()
            }
            .keyboardShortcut(.defaultAction)
        case .installerOpened:
            prominentTitaniumButton("重新打开安装器") {
                store.openDownloadedUpdateInstaller()
            }
        }
    }

    private func formattedVersion(_ raw: String) -> String {
        raw.hasPrefix("v") || raw.hasPrefix("V") ? raw : "v\(raw)"
    }

    private struct ReleaseHighlightLine {
        let text: String
        let isHeading: Bool
        let isBullet: Bool
    }

    private static func formattedReleaseHighlights(from rawNotes: String) -> [ReleaseHighlightLine] {
        var result: [ReleaseHighlightLine] = []
        for rawLine in rawNotes.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if trimmed.hasPrefix("#") {
                let heading = trimmed.drop(while: { $0 == "#" || $0 == " " })
                if !heading.isEmpty {
                    result.append(ReleaseHighlightLine(text: String(heading), isHeading: true, isBullet: false))
                }
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ") {
                let bullet = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if !bullet.isEmpty {
                    result.append(ReleaseHighlightLine(text: bullet, isHeading: false, isBullet: true))
                }
            } else {
                result.append(ReleaseHighlightLine(text: trimmed, isHeading: false, isBullet: false))
            }
        }
        return result
    }

    private var statusTitle: String {
        switch store.appUpdateState {
        case .idle, .checking:
            return CNL10n.string("正在检查最新版本…")
        case .noPublishedRelease:
            return CNL10n.string("尚未发布正式版本")
        case .updateAvailable(_, let release):
            return CNL10n.format("发现新版本 %@", release.updateDisplayVersion)
        case .upToDate:
            return CNL10n.string("已经是最新正式版本")
        case .localVersionAhead:
            return CNL10n.string("当前版本比最新 Release 更新")
        case .failed:
            return CNL10n.string("暂时无法检查更新")
        }
    }

    private var statusDetail: String {
        switch store.appUpdateState {
        case .idle:
            return AppMetadata.displayVersion
        case .checking(let currentVersion):
            return CNL10n.format("当前版本 %@，正在依次读取官方镜像与 GitHub 公开清单。", currentVersion)
        case .noPublishedRelease(let currentVersion):
            return CNL10n.format(
                "当前版本为 %@。仓库目前没有正式 Release；维护者发布后，这里会自动参与版本比较。",
                currentVersion
            )
        case .updateAvailable(let currentVersion, let release):
            if release.installerPackage != nil {
                return CNL10n.format(
                    "来源：%@。支持断点续传并自动回退下载源。",
                    CNL10n.string(release.source.displayName)
                )
            }
            return CNL10n.format(
                "当前版本 %@，最新正式版本 %@。这个 Release 没有符合要求的 PKG，请前往官网或 GitHub 核对说明并手动下载。",
                currentVersion,
                release.version.description
            )
        case .upToDate(let currentVersion, let release):
            return CNL10n.format(
                "当前版本 %@ 已与 %@ 最新正式版本一致。",
                currentVersion,
                CNL10n.string(release.source.displayName)
            )
        case .localVersionAhead(let currentVersion, let release):
            return CNL10n.format(
                "当前版本 %@，%@ 最新正式版本 %@。你可能正在使用开发构建。",
                currentVersion,
                CNL10n.string(release.source.displayName),
                release.version.description
            )
        case .failed(_, let message):
            return message
        }
    }

    private var statusSymbol: String {
        switch store.appUpdateState {
        case .updateAvailable: return "arrow.down.circle.fill"
        case .upToDate: return "checkmark.seal.fill"
        case .localVersionAhead: return "hammer.circle.fill"
        case .noPublishedRelease: return "shippingbox"
        case .failed: return "exclamationmark.triangle.fill"
        case .idle, .checking: return "arrow.triangle.2.circlepath"
        }
    }

    private var statusTint: Color {
        switch store.appUpdateState {
        case .updateAvailable: return titaniumAccent
        case .upToDate: return successAccent
        case .localVersionAhead, .noPublishedRelease: return CNTheme.warning
        case .failed: return CNTheme.danger
        case .idle, .checking: return titaniumAccent
        }
    }

    private var shouldShowReleaseNotes: Bool {
        if case .updateAvailable = store.appUpdateState { return true }
        return false
    }

    private var showsGitHubButton: Bool {
        switch store.appUpdateState {
        case .noPublishedRelease, .localVersionAhead:
            return true
        default:
            return false
        }
    }

    private var gitHubButtonTitle: String {
        CNL10n.string("查看 GitHub 发布页")
    }
}

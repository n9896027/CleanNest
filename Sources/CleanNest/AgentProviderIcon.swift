import AppKit
import CleanNestCore
import SwiftUI

/// Uses the icon from the locally installed App bundle. CleanNest does not
/// redistribute third-party artwork; a neutral symbol is shown when no exact
/// App identity can be resolved on this Mac.
struct AgentProviderIcon: View {
    let provider: AgentWorkspaceProvider
    let rule: AgentProviderRule?
    let size: CGFloat
    let fallbackTint: Color

    var body: some View {
        AgentLocalAppIcon(size: size, fallbackSymbol: fallbackSymbol, fallbackTint: fallbackTint,
                          request: .provider(rule ?? AgentRuleCatalog.builtIn.rule(for: provider)))
    }

    private var fallbackSymbol: String {
        switch provider {
        case .codex: return "chevron.left.forwardslash.chevron.right"
        case .claude: return "terminal"
        case .piAgent: return "circle.hexagongrid"
        case .kimi: return "moon.stars"
        case .workBuddy: return "person.2"
        case .hermes: return "wing"
        case .openClaw: return "pawprint.fill"
        case .trae: return "chevron.left.forwardslash.chevron.right"
        case .miniMaxHub: return "square.grid.2x2"
        case .xiaoyunque: return "bird.fill"
        case .cursor: return "cursorarrow.rays"
        case .windsurf: return "wind"
        case .t3Code: return "sparkles.rectangle.stack"
        case .orca: return "sparkles.tv"
        }
    }
}

struct AgentDesktopProductIcon: View {
    let installation: AgentDesktopInstallation
    let size: CGFloat

    var body: some View {
        AgentLocalAppIcon(size: size, fallbackSymbol: "desktopcomputer", fallbackTint: CNTheme.accent,
                          request: .path(installation.application.url.path))
    }
}

struct AgentDesktopCandidateIcon: View {
    let candidate: AgentDesktopCandidate
    let size: CGFloat

    var body: some View {
        AgentLocalAppIcon(size: size, fallbackSymbol: "questionmark.app.dashed", fallbackTint: CNTheme.warning,
                          request: .path(candidate.application.url.path))
    }
}

struct AgentRelatedSoftwareIcon: View {
    let software: AgentRelatedSoftwareInstallation
    let size: CGFloat

    var body: some View {
        AgentLocalAppIcon(size: size, fallbackSymbol: "puzzlepiece.extension", fallbackTint: CNTheme.cyan,
                          request: .path(software.application.url.path))
    }
}

private struct AgentLocalAppIcon: View {
    let size: CGFloat
    let fallbackSymbol: String
    let fallbackTint: Color
    let request: ApplicationIconCache.Request

    var body: some View {
        ApplicationIconView(request: request) { icon in
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .shadow(color: .black.opacity(0.16), radius: max(1, size * 0.08), y: 1)
            } else {
                Image(systemName: fallbackSymbol)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(fallbackTint)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        fallbackTint.opacity(0.10),
                        in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    )
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

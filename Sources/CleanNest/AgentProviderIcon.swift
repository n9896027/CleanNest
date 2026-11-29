import AppKit
import CleanNestCore
import Darwin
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
        AgentLocalAppIcon(size: size, fallbackSymbol: fallbackSymbol, fallbackTint: fallbackTint) {
            AgentAppIconResolver.icon(for: provider, rule: rule)
        }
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
        }
    }
}

struct AgentDesktopProductIcon: View {
    let installation: AgentDesktopInstallation
    let size: CGFloat

    var body: some View {
        AgentLocalAppIcon(size: size, fallbackSymbol: "desktopcomputer", fallbackTint: CNTheme.accent) {
            AgentAppIconResolver.icon(for: installation)
        }
    }
}

struct AgentDesktopCandidateIcon: View {
    let candidate: AgentDesktopCandidate
    let size: CGFloat

    var body: some View {
        AgentLocalAppIcon(size: size, fallbackSymbol: "questionmark.app.dashed", fallbackTint: CNTheme.warning) {
            AgentAppIconResolver.icon(for: candidate)
        }
    }
}

struct AgentRelatedSoftwareIcon: View {
    let software: AgentRelatedSoftwareInstallation
    let size: CGFloat

    var body: some View {
        AgentLocalAppIcon(size: size, fallbackSymbol: "puzzlepiece.extension", fallbackTint: CNTheme.cyan) {
            AgentAppIconResolver.icon(for: software)
        }
    }
}

private struct AgentLocalAppIcon: View {
    let size: CGFloat
    let fallbackSymbol: String
    let fallbackTint: Color
    let resolve: () -> NSImage?

    var body: some View {
        Group {
            if let icon = resolve() {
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

@MainActor
private enum AgentAppIconResolver {
    private struct FileSignature: Equatable {
        let bundleDeviceID: Int32
        let bundleInode: UInt64
        let bundleMtimeSec: Int
        let bundleMtimeNsec: Int
        let infoInode: UInt64
        let infoMtimeSec: Int
        let infoMtimeNsec: Int
    }

    private struct Cached {
        let signature: FileSignature?
        let image: NSImage?
    }

    private static var cache: [String: Cached] = [:]
    private static var ruleRevision = AgentRuleCatalog.builtIn.revision
    private static let applicationRoots = [
        URL(fileURLWithPath: "/Applications", isDirectory: true),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
    ]

    static func refreshRules(revision: String) {
        guard ruleRevision != revision else { return }
        ruleRevision = revision
        cache.removeAll()
    }

    static func icon(for installation: AgentDesktopInstallation) -> NSImage? {
        refreshRules(revision: installation.ruleRevision)
        let signature = fileSignature(at: installation.application.url)
        return cached(
            key: installation.cacheKey,
            signature: signature,
            appURL: installation.application.url
        )
    }

    static func icon(for candidate: AgentDesktopCandidate) -> NSImage? {
        cached(
            key: "candidate:" + candidate.copyID,
            signature: fileSignature(at: candidate.application.url),
            appURL: candidate.application.url
        )
    }

    static func icon(for software: AgentRelatedSoftwareInstallation) -> NSImage? {
        cached(
            key: "related:" + software.copyID,
            signature: fileSignature(at: software.application.url),
            appURL: software.application.url
        )
    }

    static func icon(for provider: AgentWorkspaceProvider, rule suppliedRule: AgentProviderRule?) -> NSImage? {
        guard let rule = suppliedRule ?? AgentRuleCatalog.builtIn.rule(for: provider) else { return nil }
        for identifier in rule.bundleIdentifiers {
            if let appURL = ApplicationIconCache.applicationURL(forBundleIdentifier: identifier) {
                let normalizedPath = CleanNestPath.fastNormalized(appURL.path)
                let key = "\(provider.rawValue)|\(identifier)|\(normalizedPath)|\(ruleRevision)"
                return cached(key: key, signature: fileSignature(at: appURL), appURL: appURL)
            }
        }

        for name in rule.applicationNames {
            for root in applicationRoots {
                let appURL = root.appendingPathComponent(name).appendingPathExtension("app")
                guard let signature = fileSignature(at: appURL) else { continue }
                let normalizedPath = CleanNestPath.fastNormalized(appURL.path)
                let key = "\(provider.rawValue)|\(name)|\(normalizedPath)|\(ruleRevision)"
                return cached(key: key, signature: signature, appURL: appURL)
            }
        }
        return nil
    }

    private static func cached(key: String, signature: FileSignature?, appURL: URL) -> NSImage? {
        if let cached = cache[key], cached.signature == signature { return cached.image }
        cache.removeValue(forKey: key)
        guard signature != nil,
              appURL.pathExtension.caseInsensitiveCompare("app") == .orderedSame else {
            cache[key] = Cached(signature: signature, image: nil)
            return nil
        }
        let image = NSWorkspace.shared.icon(forFile: appURL.path)
        cache[key] = Cached(signature: signature, image: image)
        return image
    }

    private static func fileSignature(at url: URL) -> FileSignature? {
        var bundleInfo = stat()
        let bundlePath = url.path
        guard bundlePath.withCString({ stat($0, &bundleInfo) }) == 0 else {
            return nil
        }
        var plistInfo = stat()
        let plistPath = bundlePath + "/Contents/Info.plist"
        let hasPlist = plistPath.withCString { stat($0, &plistInfo) } == 0
        return FileSignature(
            bundleDeviceID: bundleInfo.st_dev,
            bundleInode: UInt64(bundleInfo.st_ino),
            bundleMtimeSec: bundleInfo.st_mtimespec.tv_sec,
            bundleMtimeNsec: bundleInfo.st_mtimespec.tv_nsec,
            infoInode: hasPlist ? UInt64(plistInfo.st_ino) : 0,
            infoMtimeSec: hasPlist ? plistInfo.st_mtimespec.tv_sec : 0,
            infoMtimeNsec: hasPlist ? plistInfo.st_mtimespec.tv_nsec : 0
        )
    }
}

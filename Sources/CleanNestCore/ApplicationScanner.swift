import CoreServices
import Darwin
import Foundation

public enum ApplicationSortOrder: String, CaseIterable, Identifiable, Codable, Sendable {
    case name = "名称"
    case size = "体积"
    case lastOpened = "上次打开"

    public var id: String { rawValue }
}

public enum OrphanedLeftoverLocation: String, CaseIterable, Codable, Hashable, Sendable {
    case caches = "Library/Caches"
    case savedApplicationState = "Library/Saved Application State"
    case httpStorages = "Library/HTTPStorages"
    case preferences = "Library/Preferences"

    public var displayName: String {
        switch self {
        case .caches: return "缓存（Caches）"
        case .savedApplicationState: return "窗口状态（Saved Application State）"
        case .httpStorages: return "网络存储（HTTPStorages）"
        case .preferences: return "偏好设置（Preferences）"
        }
    }
}

public enum OrphanedLeftoverConfidence: String, Codable, Hashable, Sendable {
    case corroborated
    case standalonePreference
}

public struct OrphanedLeftoverItem: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let bundleIdentifier: String
    public let location: OrphanedLeftoverLocation
    public let name: String
    public let url: URL
    public let allocatedBytes: Int64
    public let modifiedAt: Date
    public let inactiveDays: Int
    public let fileIdentity: CleanupFileIdentity
    public let verificationSummary: [String]
    public let confidence: OrphanedLeftoverConfidence

    public init(
        bundleIdentifier: String,
        location: OrphanedLeftoverLocation,
        name: String,
        url: URL,
        allocatedBytes: Int64,
        modifiedAt: Date,
        inactiveDays: Int,
        fileIdentity: CleanupFileIdentity,
        verificationSummary: [String],
        confidence: OrphanedLeftoverConfidence = .corroborated
    ) {
        self.id = url.standardizedFileURL.path
        self.bundleIdentifier = bundleIdentifier
        self.location = location
        self.name = name
        self.url = url.standardizedFileURL
        self.allocatedBytes = max(0, allocatedBytes)
        self.modifiedAt = modifiedAt
        self.inactiveDays = max(0, inactiveDays)
        self.fileIdentity = fileIdentity
        self.verificationSummary = verificationSummary
        self.confidence = confidence
    }

    public var asCleanupCandidate: CleanupCandidate {
        CleanupCandidate(
            id: id,
            name: name,
            url: url,
            kind: .leftover,
            allocatedBytes: allocatedBytes,
            modifiedAt: modifiedAt,
            isRecommended: false,
            detail: verificationSummary.joined(separator: " · "),
            fileIdentity: fileIdentity
        )
    }
}

public struct OrphanedLeftoverScanResult: Equatable, Sendable {
    public let items: [OrphanedLeftoverItem]
    public let standalonePreferenceItems: [OrphanedLeftoverItem]
    public let examinedEntryCount: Int
    public let rejectedInstalledCount: Int
    public let rejectedAppleOrSystemCount: Int
    public let rejectedEmbeddedSDKOrRuntimeCount: Int
    public let rejectedRecentCount: Int
    public let rejectedFormatOrSymlinkCount: Int

    public init(
        items: [OrphanedLeftoverItem],
        standalonePreferenceItems: [OrphanedLeftoverItem] = [],
        examinedEntryCount: Int,
        rejectedInstalledCount: Int,
        rejectedAppleOrSystemCount: Int,
        rejectedEmbeddedSDKOrRuntimeCount: Int = 0,
        rejectedRecentCount: Int,
        rejectedFormatOrSymlinkCount: Int
    ) {
        self.items = items
        self.standalonePreferenceItems = standalonePreferenceItems
        self.examinedEntryCount = examinedEntryCount
        self.rejectedInstalledCount = rejectedInstalledCount
        self.rejectedAppleOrSystemCount = rejectedAppleOrSystemCount
        self.rejectedEmbeddedSDKOrRuntimeCount = rejectedEmbeddedSDKOrRuntimeCount
        self.rejectedRecentCount = rejectedRecentCount
        self.rejectedFormatOrSymlinkCount = rejectedFormatOrSymlinkCount
    }
}

/// Injectable environment probes for `OrphanedLeftoverScanner` so unit tests
/// run 100% deterministically without touching host LaunchServices or processes.
public struct OrphanedLeftoverEnvironment: Sendable {
    public typealias LaunchServicesLookup = @Sendable (String) -> [URL]
    public typealias RunningBundleIDProbe = @Sendable () -> Set<String>

    public let applicationRoots: [URL]
    public let launchAgentRoots: [URL]
    public let launchServicesLookup: LaunchServicesLookup
    public let runningBundleIDsProbe: RunningBundleIDProbe

    public init(
        applicationRoots: [URL],
        launchAgentRoots: [URL],
        launchServicesLookup: @escaping LaunchServicesLookup,
        runningBundleIDsProbe: @escaping RunningBundleIDProbe
    ) {
        self.applicationRoots = applicationRoots.map(\.standardizedFileURL)
        self.launchAgentRoots = launchAgentRoots.map(\.standardizedFileURL)
        self.launchServicesLookup = launchServicesLookup
        self.runningBundleIDsProbe = runningBundleIDsProbe
    }

    public static func live(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        additionalRunningBundleIdentifiers: Set<String> = []
    ) -> OrphanedLeftoverEnvironment {
        let home = homeDirectory.standardizedFileURL
        let trashPath = home.appendingPathComponent(".Trash", isDirectory: true)
            .resolvingSymlinksInPath().standardizedFileURL.path
        return OrphanedLeftoverEnvironment(
            applicationRoots: [
                URL(fileURLWithPath: "/Applications", isDirectory: true),
                URL(fileURLWithPath: "/Applications/Utilities", isDirectory: true),
                home.appendingPathComponent("Applications", isDirectory: true),
                URL(fileURLWithPath: "/System/Applications", isDirectory: true),
                URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true),
                URL(fileURLWithPath: "/System/Library/CoreServices", isDirectory: true)
            ],
            launchAgentRoots: [
                home.appendingPathComponent("Library/LaunchAgents", isDirectory: true),
                URL(fileURLWithPath: "/Library/LaunchAgents", isDirectory: true),
                URL(fileURLWithPath: "/Library/LaunchDaemons", isDirectory: true)
            ],
            launchServicesLookup: { bundleID in
                guard let raw = LSCopyApplicationURLsForBundleIdentifier(bundleID as CFString, nil)?
                    .takeRetainedValue() as? [URL] else {
                    return []
                }
                return raw.compactMap { url -> URL? in
                    let resolved = url.resolvingSymlinksInPath().standardizedFileURL
                    guard FileManager.default.fileExists(atPath: resolved.path),
                          !resolved.path.hasPrefix(trashPath + "/") else {
                        return nil
                    }
                    return resolved
                }
            },
            runningBundleIDsProbe: {
                var result = additionalRunningBundleIdentifiers
                let inspector = ProcessMemoryInspector()
                for execPath in inspector.runningExecutablePaths() {
                    result.formUnion(
                        OrphanedLeftoverScanner.extractBundleIdentifiers(fromExecutablePath: execPath)
                    )
                }
                return result
            }
        )
    }
}

/// Evidence-gated scanner for orphaned reverse-DNS leftover entries left behind
/// by Finder-trashed applications. Strictly inspects ONLY:
/// - `~/Library/Caches`
/// - `~/Library/Saved Application State`
/// - `~/Library/HTTPStorages`
/// - `~/Library/Preferences`
/// Never targets `Application Support` or `Group Containers`, strictly excludes
/// `com.apple.*`, requires >= 30 days age, cross-checks 6 live installation
/// signals, rejects symlinks, and defaults every item unchecked.
public struct OrphanedLeftoverScanner: Sendable {
    public static let minimumAgeDays = 30

    private static let allowedReverseDNSFirstSegments: Set<String> = [
        "com", "org", "net", "io", "app", "dev", "ai", "co", "me", "us",
        "uk", "de", "fr", "jp", "cn", "edu", "gov", "tv", "gg", "ch",
        "nl", "se", "info", "biz", "xyz", "pro", "tech", "cloud", "so",
        "sh", "cc", "im", "to", "it", "es", "ca", "au", "ru", "kr",
        "tw", "hk", "sg", "nz", "be", "at", "pl", "cz", "fi", "no",
        "dk", "eu", "in", "br", "mx", "il", "za", "id", "vn", "my",
        "ph", "th"
    ]

    public let homeDirectory: URL
    public let minimumAgeDays: Int
    public let environment: OrphanedLeftoverEnvironment

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        minimumAgeDays: Int = Self.minimumAgeDays,
        environment: OrphanedLeftoverEnvironment? = nil
    ) {
        let home = homeDirectory.standardizedFileURL
        self.homeDirectory = home
        self.minimumAgeDays = max(1, minimumAgeDays)
        self.environment = environment ?? OrphanedLeftoverEnvironment.live(homeDirectory: home)
    }

    public static func extractReverseDNSBundleID(
        from filename: String,
        location: OrphanedLeftoverLocation
    ) -> String? {
        guard !filename.isEmpty, !filename.hasPrefix(".") else { return nil }
        let candidate: String
        switch location {
        case .preferences:
            guard filename.hasSuffix(".plist") else { return nil }
            candidate = String(filename.dropLast(".plist".count))
        case .savedApplicationState:
            guard filename.hasSuffix(".savedState") else { return nil }
            candidate = String(filename.dropLast(".savedState".count))
        case .caches, .httpStorages:
            candidate = filename
        }
        guard isValidReverseDNSBundleIdentifier(candidate) else { return nil }
        return candidate
    }

    public static func isExcludedAppleOrSystemBundleID(_ bundleID: String) -> Bool {
        let lowered = bundleID.lowercased()
        return lowered == "com.apple"
            || lowered.hasPrefix("com.apple.")
            || lowered.hasPrefix("apple.")
            || lowered.hasPrefix("group.")
            || lowered.hasPrefix("system.")
            || lowered == "com.zone.cleannest"
            || lowered.hasPrefix("com.zone.cleannest.")
    }

    public static func isValidReverseDNSBundleIdentifier(_ candidate: String) -> Bool {
        guard candidate.count >= 6, candidate.count <= 160 else { return false }
        guard !candidate.hasPrefix("."), !candidate.hasSuffix("."), !candidate.contains("..") else {
            return false
        }
        let segments = candidate.split(separator: ".", omittingEmptySubsequences: false)
        guard segments.count >= 3 else { return false }
        guard allowedReverseDNSFirstSegments.contains(segments[0].lowercased()) else { return false }
        for segment in segments {
            guard !segment.isEmpty, let first = segment.unicodeScalars.first else { return false }
            guard CharacterSet.alphanumerics.contains(first) && first.isASCII else { return false }
            for scalar in segment.unicodeScalars {
                guard scalar.isASCII else { return false }
                let allowed = CharacterSet.alphanumerics.contains(scalar)
                    || scalar == "-" || scalar == "_"
                guard allowed else { return false }
            }
        }
        return true
    }

    private static let embeddedSDKOrFrameworkPrefixes: [String] = [
        "com.firebase",
        "com.google.gmp",
        "com.google.firebase",
        "com.google.keystone",
        "com.segment",
        "com.github.electron",
        "com.unisdk",
        "org.sparkle-project",
        "io.sentry",
        "com.getsentry",
        "com.bugsnag",
        "com.mixpanel",
        "com.amplitude",
        "com.plausiblelabs",
        "net.hockeyapp",
        "com.microsoft.appcenter",
        "org.chromium",
        "com.squirrel",
        "com.electron-builder",
        "com.datadoghq",
        "com.braze",
        "com.appboy",
        "com.adjust",
        "com.appsflyer",
        "com.branch",
        "com.onesignal",
        "io.fabric",
        "com.crashlytics",
        "org.mozilla.crashreporter",
        "com.tencentsdk",
        "com.tencent.bugly"
    ]

    private static let activeRuntimeCacheMappings: [(bundlePrefixes: [String], relativeDirectories: [String])] = [
        (
            bundlePrefixes: ["org.webkit.playwright", "com.microsoft.playwright"],
            relativeDirectories: ["Library/Caches/ms-playwright", ".cache/ms-playwright", "Library/Caches/playwright"]
        ),
        (
            bundlePrefixes: ["org.chromium.chromium", "com.google.chrome.for.testing"],
            relativeDirectories: ["Library/Caches/ms-playwright", ".cache/ms-playwright", "Library/Caches/puppeteer", ".cache/puppeteer"]
        ),
        (
            bundlePrefixes: ["io.cypress.cypress", "com.electron.cypress"],
            relativeDirectories: ["Library/Caches/Cypress", ".cache/Cypress"]
        ),
        (
            bundlePrefixes: ["org.python.python"],
            relativeDirectories: [".pyenv", ".local/share/uv/python", "Library/Caches/uv"]
        )
    ]

    public static func isExcludedEmbeddedSDKOrFrameworkBundleID(_ bundleID: String) -> Bool {
        let lowered = bundleID.lowercased()
        return embeddedSDKOrFrameworkPrefixes.contains { prefix in
            lowered == prefix || lowered.hasPrefix(prefix + ".")
        }
    }

    public static func isActiveRuntimeCacheBundleID(
        _ bundleID: String,
        homeDirectory: URL
    ) -> Bool {
        let lowered = bundleID.lowercased()
        for mapping in activeRuntimeCacheMappings {
            let matchesPrefix = mapping.bundlePrefixes.contains { prefix in
                lowered == prefix || lowered.hasPrefix(prefix + ".")
            }
            guard matchesPrefix else { continue }
            for relative in mapping.relativeDirectories {
                let dir = homeDirectory.appendingPathComponent(relative, isDirectory: true)
                var info = stat()
                guard dir.path.withCString({ lstat($0, &info) }) == 0,
                      (info.st_mode & S_IFMT) == S_IFDIR else {
                    continue
                }
                if !FileTree.directChildren(of: dir, includingHidden: false).isEmpty {
                    return true
                }
            }
        }
        return false
    }

    /// Extracts every bundle identifier along an executable path, including
    /// nested `.app`, `.appex`, and `.xpc` bundles (e.g., `Docker.app` and its
    /// nested `Docker Desktop.app`).
    public static func extractBundleIdentifiers(fromExecutablePath executablePath: String) -> Set<String> {
        let standardized = URL(fileURLWithPath: executablePath).standardizedFileURL
        let components = standardized.pathComponents
        guard !components.isEmpty else { return [] }
        let trackedExtensions: Set<String> = ["app", "appex", "xpc"]
        var identifiers = Set<String>()
        var current = URL(fileURLWithPath: "/", isDirectory: true)
        for component in components {
            if component == "/" { continue }
            current.appendPathComponent(component, isDirectory: true)
            let ext = current.pathExtension.lowercased()
            if trackedExtensions.contains(ext),
               let bundleID = ApplicationScanner.readBundleIdentifierFromInfoPlist(inBundleDirectory: current) {
                identifiers.insert(bundleID)
            }
        }
        return identifiers
    }

    public func scan(now: Date = Date()) async -> OrphanedLeftoverScanResult {
        let homeDirectory = self.homeDirectory
        let minimumAgeDays = self.minimumAgeDays
        let environment = self.environment

        return await Task.detached(priority: .userInitiated) {
            let installedBundleIDs = ApplicationScanner.collectInstalledBundleIdentifiers(roots: environment.applicationRoots)
            let launchAgentLabels = Self.collectLaunchAgentLabels(roots: environment.launchAgentRoots)
            let runningBundleIDs = environment.runningBundleIDsProbe()
            let knownActiveOrInstalledLowered = Set(
                (installedBundleIDs.union(launchAgentLabels).union(runningBundleIDs))
                    .map { $0.lowercased() }
            )

            let policy = SafePathPolicy(homeDirectory: homeDirectory)
            let ageThresholdSeconds = Double(minimumAgeDays) * 86_400
            var rawItems: [OrphanedLeftoverItem] = []
            var examined = 0
            var rejectedInstalled = 0
            var rejectedApple = 0
            var rejectedEmbeddedSDKOrRuntime = 0
            var rejectedRecent = 0
            var rejectedFormatOrSymlink = 0

            for location in OrphanedLeftoverLocation.allCases {
                let root = homeDirectory.appendingPathComponent(location.rawValue, isDirectory: true)
                guard CleanupScanRootInspector.status(of: root, relativeTo: homeDirectory) == .checked else {
                    continue
                }
                for child in FileTree.directChildren(of: root).prefix(1_000) {
                    guard !Task.isCancelled else { break }
                    examined += 1

                    var info = stat()
                    guard child.path.withCString({ lstat($0, &info) }) == 0 else {
                        rejectedFormatOrSymlink += 1
                        continue
                    }
                    let fileType = info.st_mode & S_IFMT
                    if fileType == S_IFLNK {
                        rejectedFormatOrSymlink += 1
                        continue
                    }
                    // Preferences must be regular .plist files; Caches/HTTPStorages/SavedState
                    // must be real directories (or regular files where valid, never specials).
                    switch location {
                    case .preferences:
                        guard fileType == S_IFREG else {
                            rejectedFormatOrSymlink += 1
                            continue
                        }
                    case .savedApplicationState:
                        guard fileType == S_IFDIR else {
                            rejectedFormatOrSymlink += 1
                            continue
                        }
                    case .caches, .httpStorages:
                        guard fileType == S_IFDIR || fileType == S_IFREG else {
                            rejectedFormatOrSymlink += 1
                            continue
                        }
                    }

                    guard let bundleID = Self.extractReverseDNSBundleID(
                        from: child.lastPathComponent,
                        location: location
                    ) else {
                        rejectedFormatOrSymlink += 1
                        continue
                    }

                    if Self.isExcludedAppleOrSystemBundleID(bundleID) {
                        rejectedApple += 1
                        continue
                    }

                    if Self.isExcludedEmbeddedSDKOrFrameworkBundleID(bundleID)
                        || Self.isActiveRuntimeCacheBundleID(bundleID, homeDirectory: homeDirectory) {
                        rejectedEmbeddedSDKOrRuntime += 1
                        continue
                    }

                    if Self.matchesAnyKnownIdentifier(bundleID, knownLowered: knownActiveOrInstalledLowered)
                        || Self.isRegisteredInLaunchServices(bundleID, lookup: environment.launchServicesLookup) {
                        rejectedInstalled += 1
                        continue
                    }

                    guard (try? policy.validateCleanupTarget(child)) != nil else {
                        rejectedFormatOrSymlink += 1
                        continue
                    }

                    let dirMtime = Date(
                        timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)
                            + TimeInterval(info.st_mtimespec.tv_nsec) / 1_000_000_000
                    )
                    let metrics = FileTree.metrics(
                        of: child,
                        skipPackages: false,
                        includeLatestModificationDate: fileType == S_IFDIR,
                        maximumEntries: 50_000,
                        stayOnFileSystem: true
                    )
                    guard metrics.allocatedBytes > 0 else { continue }
                    let effectiveModifiedAt: Date
                    if let newestChild = metrics.latestModificationDate {
                        effectiveModifiedAt = max(dirMtime, newestChild)
                    } else {
                        effectiveModifiedAt = dirMtime
                    }
                    let elapsed = now.timeIntervalSince(effectiveModifiedAt)
                    guard elapsed >= ageThresholdSeconds else {
                        rejectedRecent += 1
                        continue
                    }

                    guard let identity = try? CleanupFileIdentity.captureItem(at: child) else {
                        rejectedFormatOrSymlink += 1
                        continue
                    }

                    let inactiveDays = max(minimumAgeDays, Int(elapsed / 86_400))
                    let evidence = [
                        CoreText.format("精确反向 DNS：%@", "\(bundleID)"),
                        "LaunchServices、已安装与嵌套组件、运行进程及 LaunchAgents 均未匹配",
                        CoreText.format("%@ 天未修改（≥ %@ 天）", "\(inactiveDays)", "\(minimumAgeDays)")
                    ]
                    rawItems.append(
                        OrphanedLeftoverItem(
                            bundleIdentifier: bundleID,
                            location: location,
                            name: child.lastPathComponent,
                            url: child,
                            allocatedBytes: metrics.allocatedBytes,
                            modifiedAt: effectiveModifiedAt,
                            inactiveDays: inactiveDays,
                            fileIdentity: identity,
                            verificationSummary: evidence,
                            confidence: .corroborated
                        )
                    )
                }
            }

            // Require corroborating non-Preferences evidence for primary orphaned
            // leftovers; strictly separate standalone Preference plists so 4 KB
            // uncorroborated preference files never mix with actionable leftovers.
            let corroboratedNonPrefBundleIDs = Set(
                rawItems
                    .filter { $0.location != .preferences }
                    .map { $0.bundleIdentifier.lowercased() }
            )

            var primaryItems: [OrphanedLeftoverItem] = []
            var standalonePreferences: [OrphanedLeftoverItem] = []

            for item in rawItems {
                if item.location == .preferences {
                    if corroboratedNonPrefBundleIDs.contains(item.bundleIdentifier.lowercased()) {
                        primaryItems.append(
                            OrphanedLeftoverItem(
                                bundleIdentifier: item.bundleIdentifier,
                                location: item.location,
                                name: item.name,
                                url: item.url,
                                allocatedBytes: item.allocatedBytes,
                                modifiedAt: item.modifiedAt,
                                inactiveDays: item.inactiveDays,
                                fileIdentity: item.fileIdentity,
                                verificationSummary: item.verificationSummary + ["存在同 Bundle ID 的非偏好残留佐证"],
                                confidence: .corroborated
                            )
                        )
                    } else {
                        standalonePreferences.append(
                            OrphanedLeftoverItem(
                                bundleIdentifier: item.bundleIdentifier,
                                location: item.location,
                                name: item.name,
                                url: item.url,
                                allocatedBytes: item.allocatedBytes,
                                modifiedAt: item.modifiedAt,
                                inactiveDays: item.inactiveDays,
                                fileIdentity: item.fileIdentity,
                                verificationSummary: item.verificationSummary + ["仅见独立偏好文件，缺少缓存/状态目录佐证"],
                                confidence: .standalonePreference
                            )
                        )
                    }
                } else {
                    primaryItems.append(item)
                }
            }

            let sortComparator: (OrphanedLeftoverItem, OrphanedLeftoverItem) -> Bool = {
                if $0.allocatedBytes != $1.allocatedBytes {
                    return $0.allocatedBytes > $1.allocatedBytes
                }
                return $0.bundleIdentifier.localizedCaseInsensitiveCompare($1.bundleIdentifier) == .orderedAscending
            }

            return OrphanedLeftoverScanResult(
                items: primaryItems.sorted(by: sortComparator),
                standalonePreferenceItems: standalonePreferences.sorted(by: sortComparator),
                examinedEntryCount: examined,
                rejectedInstalledCount: rejectedInstalled,
                rejectedAppleOrSystemCount: rejectedApple,
                rejectedEmbeddedSDKOrRuntimeCount: rejectedEmbeddedSDKOrRuntime,
                rejectedRecentCount: rejectedRecent,
                rejectedFormatOrSymlinkCount: rejectedFormatOrSymlink
            )
        }.value
    }

    private static func collectLaunchAgentLabels(roots: [URL]) -> Set<String> {
        var labels = Set<String>()
        for root in roots {
            for child in FileTree.directChildren(of: root).prefix(2_048) where child.pathExtension.lowercased() == "plist" {
                let stem = child.deletingPathExtension().lastPathComponent
                if !stem.isEmpty { labels.insert(stem) }
                if let data = try? Data(contentsOf: child, options: [.mappedIfSafe]),
                   data.count <= 1_048_576,
                   let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                   let label = plist["Label"] as? String,
                   !label.isEmpty {
                    labels.insert(label)
                }
            }
        }
        return labels
    }

    private static func matchesAnyKnownIdentifier(
        _ bundleID: String,
        knownLowered: Set<String>
    ) -> Bool {
        let lowered = bundleID.lowercased()
        if knownLowered.contains(lowered) { return true }
        for known in knownLowered {
            if lowered.hasPrefix(known + ".") || known.hasPrefix(lowered + ".") {
                return true
            }
        }
        return false
    }

    private static func isRegisteredInLaunchServices(
        _ bundleID: String,
        lookup: OrphanedLeftoverEnvironment.LaunchServicesLookup
    ) -> Bool {
        if !lookup(bundleID).isEmpty { return true }
        let segments = bundleID.split(separator: ".")
        if segments.count >= 4 {
            let parentID = segments.dropLast().joined(separator: ".")
            if !lookup(parentID).isEmpty { return true }
        }
        return false
    }
}

public struct ApplicationScanner: Sendable {
    public let homeDirectory: URL
    private let dependencyGraphBuilder: ApplicationDependencyGraphBuilder

    private static let nestedBundleExtensions: Set<String> = [
        "app", "appex", "xpc", "framework", "bundle", "plugin",
        "qlgenerator", "mdimporter", "prefpane"
    ]

    private static let skippedNestedDirectoryNames: Set<String> = [
        "_CodeSignature", "Headers", "PrivateHeaders", "Modules",
        "node_modules", ".git", "SDKs", "Documentation", "locales", "fonts"
    ]

    public init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.dependencyGraphBuilder = ApplicationDependencyGraphBuilder(homeDirectory: homeDirectory)
    }

    /// Recursively collects `CFBundleIdentifier` values from top-level `.app`
    /// bundles under `roots` and all nested `.app`, `.appex`, `.xpc`,
    /// `.framework`, and `.bundle` payloads inside them without following
    /// symlinks.
    public static func collectInstalledBundleIdentifiers(
        roots: [URL],
        maximumDepthPerApp: Int = 8,
        maximumDirectoriesPerApp: Int = 5_000
    ) -> Set<String> {
        var identifiers = Set<String>()
        var topLevelApps: [URL] = []

        for root in roots {
            for child in FileTree.directChildren(of: root) {
                var info = stat()
                guard child.path.withCString({ lstat($0, &info) }) == 0,
                      (info.st_mode & S_IFMT) == S_IFDIR else {
                    continue
                }
                let ext = child.pathExtension.lowercased()
                if ext == "app" {
                    topLevelApps.append(child)
                } else if !nestedBundleExtensions.contains(ext) {
                    // Also inspect 1-level vendor subfolders inside /Applications (e.g. /Applications/Utilities).
                    for grandChild in FileTree.directChildren(of: child) where grandChild.pathExtension.lowercased() == "app" {
                        var grandInfo = stat()
                        guard grandChild.path.withCString({ lstat($0, &grandInfo) }) == 0,
                              (grandInfo.st_mode & S_IFMT) == S_IFDIR else {
                            continue
                        }
                        topLevelApps.append(grandChild)
                    }
                }
            }
        }

        for appURL in topLevelApps {
            collectNestedBundleIdentifiers(
                inside: appURL,
                maximumDepth: maximumDepthPerApp,
                maximumDirectories: maximumDirectoriesPerApp,
                into: &identifiers
            )
        }
        return identifiers
    }

    public static func readBundleIdentifierFromInfoPlist(inBundleDirectory directory: URL) -> String? {
        let candidates = [
            directory.appendingPathComponent("Contents/Info.plist", isDirectory: false),
            directory.appendingPathComponent("Resources/Info.plist", isDirectory: false),
            directory.appendingPathComponent("Info.plist", isDirectory: false)
        ]
        for plistURL in candidates {
            if let identifier = readBundleIdentifier(fromPlistAt: plistURL) {
                return identifier
            }
        }
        return nil
    }

    private static func readBundleIdentifier(fromPlistAt plistURL: URL) -> String? {
        var info = stat()
        guard plistURL.path.withCString({ lstat($0, &info) }) == 0,
              (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size > 0,
              info.st_size <= 1_048_576,
              let data = try? Data(contentsOf: plistURL, options: [.mappedIfSafe]),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let raw = plist["CFBundleIdentifier"] as? String else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func collectNestedBundleIdentifiers(
        inside appURL: URL,
        maximumDepth: Int,
        maximumDirectories: Int,
        into identifiers: inout Set<String>
    ) {
        if let topID = readBundleIdentifierFromInfoPlist(inBundleDirectory: appURL) {
            identifiers.insert(topID)
        }

        var queue: [(url: URL, depth: Int, parentName: String)] = [(appURL, 0, "")]
        var cursor = 0
        var visitedDirectories = 0

        while cursor < queue.count, visitedDirectories < maximumDirectories {
            let current = queue[cursor]
            cursor += 1
            guard current.depth < maximumDepth else { continue }

            guard let children = try? FileManager.default.contentsOfDirectory(
                at: current.url,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            for child in children {
                let name = child.lastPathComponent
                if skippedNestedDirectoryNames.contains(name) || name.hasSuffix(".lproj") {
                    continue
                }
                var info = stat()
                guard child.path.withCString({ lstat($0, &info) }) == 0,
                      (info.st_mode & S_IFMT) == S_IFDIR else {
                    continue
                }
                visitedDirectories += 1
                if visitedDirectories > maximumDirectories { break }

                let ext = child.pathExtension.lowercased()
                let isFrameworkVersionDir = current.parentName == "Versions" || current.url.lastPathComponent == "Versions"
                if nestedBundleExtensions.contains(ext) || isFrameworkVersionDir {
                    if let bundleID = readBundleIdentifierFromInfoPlist(inBundleDirectory: child) {
                        identifiers.insert(bundleID)
                    }
                }

                if current.depth + 1 < maximumDepth {
                    queue.append((child, current.depth + 1, name))
                }
            }
        }
    }

    public static func sort(
        _ applications: [InstalledApplication],
        by order: ApplicationSortOrder
    ) -> [InstalledApplication] {
        switch order {
        case .name:
            return applications.sorted { lhs, rhs in
                let cmp = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
                if cmp != .orderedSame { return cmp == .orderedAscending }
                return lhs.id < rhs.id
            }
        case .size:
            return applications.sorted { lhs, rhs in
                if lhs.allocatedBytes != rhs.allocatedBytes {
                    return lhs.allocatedBytes > rhs.allocatedBytes
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        case .lastOpened:
            return applications.sorted { lhs, rhs in
                switch (lhs.lastUsedAt, rhs.lastUsedAt) {
                case let (l?, r?):
                    if l != r { return l < r }
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    break
                }
                if lhs.allocatedBytes != rhs.allocatedBytes {
                    return lhs.allocatedBytes > rhs.allocatedBytes
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        }
    }

    /// Reads Spotlight `kMDItemLastUsedDate` if available; returns `nil` cleanly
    /// when Spotlight metadata is unavailable (never invents a fallback date).
    public static func readSpotlightLastUsedDate(at url: URL) -> Date? {
        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL),
              let raw = MDItemCopyAttribute(item, kMDItemLastUsedDate) else {
            return nil
        }
        return raw as? Date
    }

    public func scan() async -> [InstalledApplication] {
        await Task.detached(priority: .userInitiated) {
            let roots = [
                URL(fileURLWithPath: "/Applications", isDirectory: true),
                homeDirectory.appendingPathComponent("Applications", isDirectory: true)
            ]
            var applications: [InstalledApplication] = []

            for root in roots {
                for url in FileTree.directChildren(of: root) {
                    guard let app = Self.loadApplication(at: url, allowBackupBundle: true) else {
                        continue
                    }
                    applications.append(app)
                }
            }

            return Self.sort(applications, by: .name)
        }.value
    }

    /// Read-only inspection of a dropped or user-selected `.app` bundle for
    /// dependency-graph preview without initiating uninstall.
    public func inspectApplication(at url: URL) async -> InstalledApplication? {
        let standardized = url.standardizedFileURL
        return await Task.detached(priority: .userInitiated) {
            Self.loadApplication(at: standardized, allowBackupBundle: false)
        }.value
    }

    private static func loadApplication(
        at url: URL,
        allowBackupBundle: Bool
    ) -> InstalledApplication? {
        let isStandardApp = url.pathExtension.lowercased() == "app"
        let isBackupBundle = allowBackupBundle && !isStandardApp && SafePathPolicy.isOrphanedApplicationBackupBundle(url)
        guard isStandardApp || isBackupBundle else { return nil }

        var info = stat()
        guard url.path.withCString({ lstat($0, &info) }) == 0,
              (info.st_mode & S_IFMT) == S_IFDIR else {
            return nil
        }
        if isStandardApp {
            let plistPath = url.appendingPathComponent("Contents/Info.plist").path
            guard FileManager.default.fileExists(atPath: plistPath) else { return nil }
        }

        let resourceValues = try? url.resourceValues(forKeys: [
            .contentModificationDateKey,
            .isSymbolicLinkKey
        ])
        guard resourceValues?.isSymbolicLink != true else { return nil }
        let bundle = Bundle(url: url)
        let displayName = bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        let bundleName = bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String
        let version = bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let buildVersion = bundle?.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        let fallbackStem = Self.stemBeforeAppExtension(url.lastPathComponent)
        let resolvedName = displayName ?? bundleName ?? fallbackStem

        return InstalledApplication(
            name: resolvedName,
            bundleIdentifier: isBackupBundle ? nil : bundle?.bundleIdentifier,
            version: version,
            buildVersion: buildVersion,
            url: url,
            allocatedBytes: FileTree.allocatedSize(of: url),
            modifiedAt: resourceValues?.contentModificationDate,
            lastUsedAt: isBackupBundle ? nil : Self.readSpotlightLastUsedDate(at: url),
            fileIdentity: try? ApplicationFileIdentity.capture(at: url)
        )
    }

    public func leftovers(
        for application: InstalledApplication,
        includeProtectedAppData: Bool = false
    ) async -> [CleanupCandidate] {
        let graph = await dependencyGraph(
            for: application,
            includeProtectedAppData: includeProtectedAppData
        )
        return graph.separatelyRemovableNodes.map { node in
            CleanupCandidate(
                name: node.name,
                url: node.url,
                kind: .leftover,
                allocatedBytes: node.allocatedBytes,
                modifiedAt: node.identity?.modifiedAt,
                isRecommended: true,
                detail: node.evidence.joined(separator: " · ")
            )
        }
    }

    public func dependencyGraph(
        for application: InstalledApplication,
        includeProtectedAppData: Bool = false,
        applicationIsRunning: Bool? = nil,
        desktopProduct: AgentDesktopProductRule? = nil
    ) async -> ApplicationDependencyGraph {
        let graph = await dependencyGraphBuilder.build(
            for: application,
            includeProtectedAppData: includeProtectedAppData,
            applicationIsRunning: applicationIsRunning
        )
        guard let desktopProduct,
              let identifier = application.bundleIdentifier,
              desktopProduct.bundleIdentifiers.contains(identifier) else { return graph }
        return graph.includingDesktopProduct(desktopProduct, homeDirectory: homeDirectory)
    }

    private static func stemBeforeAppExtension(_ lastComponent: String) -> String {
        if let range = lastComponent.range(of: ".app", options: [.caseInsensitive]) {
            let prefix = String(lastComponent[..<range.lowerBound])
            if !prefix.isEmpty { return prefix }
        }
        return (lastComponent as NSString).deletingPathExtension
    }
}

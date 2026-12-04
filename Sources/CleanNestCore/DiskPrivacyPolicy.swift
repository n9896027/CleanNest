import Darwin
import Foundation

/// Privacy-sensitive areas below the current user's Library directory that a
/// recursive disk scan may not be able to enumerate without Full Disk Access.
public enum DiskPrivacySensitiveArea: String, CaseIterable, Hashable, Sendable {
    case containers = "Library/Containers"
    case groupContainers = "Library/Group Containers"
    case mobileDocuments = "Library/Mobile Documents"
    case cloudStorage = "Library/CloudStorage"
    case applicationSupport = "Library/Application Support"

    fileprivate func url(in homeDirectory: URL) -> URL {
        rawValue.split(separator: "/").reduce(homeDirectory.standardizedFileURL) { url, component in
            url.appendingPathComponent(String(component), isDirectory: true)
        }
    }
}

/// A conservative description of which privacy-sensitive areas intersect a
/// requested traversal. It is not a claim about the current macOS TCC switch.
public struct DiskPrivacyAssessment: Equatable, Sendable {
    public let sensitiveAreas: [DiskPrivacySensitiveArea]

    public init(sensitiveAreas: [DiskPrivacySensitiveArea]) {
        self.sensitiveAreas = sensitiveAreas
    }

    public var mayRequireFullDiskAccess: Bool { !sensitiveAreas.isEmpty }
}

public enum DiskPrivacyPolicy {
    private static let nonFDASkippedLibraryRelativePaths: [String] = [
        "Library/Containers",
        "Library/Group Containers",
        "Library/Daemon Containers",
        "Library/Mobile Documents",
        "Library/CloudStorage",
        "Library/Application Support",
        "Library/Caches",
        "Library/Mail",
        "Library/Messages",
        "Library/Safari",
        "Library/Calendars",
        "Library/Reminders",
        "Library/Photos",
        "Library/Cookies",
        "Library/IdentityServices",
        "Library/HomeKit",
        "Library/Sharing",
        "Library/Suggestions",
        "Library/Biome",
        "Library/IntelligencePlatform",
        "Library/PersonalizationPortrait",
        "Library/Trial",
        "Library/Accounts",
        "Library/Autosave Information",
        "Library/Metadata/CoreSpotlight",
        "Pictures/Photos Library.photoslibrary"
    ]

    private static let nonFDASkippedSystemPaths: [String] = [
        "/Library/Application Support/com.apple.TCC",
        "/System/Volumes/Data/Library/Application Support/com.apple.TCC",
        "/private/var/db/ConfigurationProfiles",
        "/System/Volumes/Data/private/var/db/ConfigurationProfiles"
    ]

    /// Reports sensitive Library areas that are either inside `root` or contain
    /// `root`. Both lexical and symlink-resolved paths are checked so a symlink
    /// cannot make a protected traversal look ordinary (or vice versa).
    public static func assessTraversal(
        root: URL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> DiskPrivacyAssessment {
        let lexicalRoot = root.standardizedFileURL
        let resolvedRoot = lexicalRoot.resolvingSymlinksInPath().standardizedFileURL
        let lexicalHome = homeDirectory.standardizedFileURL
        let resolvedHome = lexicalHome.resolvingSymlinksInPath().standardizedFileURL

        let matches = DiskPrivacySensitiveArea.allCases.filter { area in
            let lexicalArea = area.url(in: lexicalHome)
            let resolvedArea = area.url(in: resolvedHome).resolvingSymlinksInPath().standardizedFileURL
            return intersectsTraversal(lexicalRoot, lexicalArea)
                || intersectsTraversal(resolvedRoot, resolvedArea)
        }
        return DiskPrivacyAssessment(sensitiveAreas: matches)
    }

    /// Returns `true` only when `root` itself is equal to or inside a protected
    /// TCC directory. Ancestor roots such as `/`, `/Users`, `~`, or `~/Library`
    /// return `false` because they can be scanned immediately while skipping
    /// protected child subtrees via `protectedSubtreePathsWithoutFDA`.
    public static func isDirectlyProtectedTarget(
        root: URL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Bool {
        let lexicalRoot = root.standardizedFileURL
        let resolvedRoot = lexicalRoot.resolvingSymlinksInPath().standardizedFileURL
        let protectedPaths = protectedSubtreePathsWithoutFDA(homeDirectory: homeDirectory)
        return matchesOrDescendsFromAny(lexicalRoot.path, ancestors: protectedPaths)
            || matchesOrDescendsFromAny(resolvedRoot.path, ancestors: protectedPaths)
    }

    /// Standardized directory paths (both lexical `/Users/...` and APFS Data-volume
    /// firmlink `/System/Volumes/Data/Users/...` forms) skipped before `opendir`
    /// when Full Disk Access has not been confirmed, preventing sequential macOS
    /// `NSAppDataUsageDescription` / TCC prompt storms while allowing `/` and `~`
    /// analysis to complete immediately.
    public static func protectedSubtreePathsWithoutFDA(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Set<String> {
        let lexicalHome = homeDirectory.standardizedFileURL
        let resolvedHome = lexicalHome.resolvingSymlinksInPath().standardizedFileURL
        var paths = Set<String>(nonFDASkippedSystemPaths)
        let dataVolumeHomePrefix: String? = {
            let p = lexicalHome.path
            guard p.hasPrefix("/Users/") else { return nil }
            return "/System/Volumes/Data" + p
        }()

        for relative in nonFDASkippedLibraryRelativePaths {
            let lexicalURL = relative.split(separator: "/").reduce(lexicalHome) { url, part in
                url.appendingPathComponent(String(part), isDirectory: true)
            }.standardizedFileURL
            paths.insert(normalizedPath(lexicalURL.path))

            let resolvedURL = relative.split(separator: "/").reduce(resolvedHome) { url, part in
                url.appendingPathComponent(String(part), isDirectory: true)
            }.standardizedFileURL
            paths.insert(normalizedPath(resolvedURL.path))

            if let dataVolumeHomePrefix {
                paths.insert(normalizedPath(dataVolumeHomePrefix + "/" + relative))
            }
        }
        return paths
    }

    public static func matchesProtectedSubtree(
        path: String,
        excludedPaths: Set<String>
    ) -> Bool {
        guard !excludedPaths.isEmpty else { return false }
        let clean = normalizedPath(path)
        if excludedPaths.contains(clean) { return true }
        return matchesOrDescendsFromAny(clean, ancestors: excludedPaths)
    }

    private static func normalizedPath(_ path: String) -> String {
        guard path.count > 1, path.hasSuffix("/") else { return path }
        var copy = path
        while copy.count > 1 && copy.hasSuffix("/") {
            copy.removeLast()
        }
        return copy
    }

    private static func matchesOrDescendsFromAny(_ candidatePath: String, ancestors: Set<String>) -> Bool {
        let clean = normalizedPath(candidatePath)
        if ancestors.contains(clean) { return true }
        for ancestor in ancestors {
            let prefix = ancestor == "/" ? "/" : ancestor + "/"
            if clean.hasPrefix(prefix) { return true }
        }
        return false
    }

    private static func intersectsTraversal(_ lhs: URL, _ rhs: URL) -> Bool {
        isSameOrDescendant(lhs, of: rhs) || isSameOrDescendant(rhs, of: lhs)
    }

    private static func isSameOrDescendant(_ candidate: URL, of ancestor: URL) -> Bool {
        let candidatePath = candidate.standardizedFileURL.path
        let ancestorPath = ancestor.standardizedFileURL.path
        guard candidatePath != ancestorPath else { return true }
        let prefix = ancestorPath == "/" ? "/" : ancestorPath + "/"
        return candidatePath.hasPrefix(prefix)
    }
}

/// Result of a lightweight access attempt. This intentionally does not expose
/// an `authorized` state because macOS has no public API that confirms the Full
/// Disk Access switch; it only classifies what the attempted operation proved.
public enum FullDiskAccessProbeResult: Equatable, Sendable {
    case accessible
    case permissionDenied
    case indeterminate

    /// Maps a POSIX operation result to the narrowest conclusion CleanNest can
    /// safely make. A zero errno represents success; only EACCES and EPERM are
    /// treated as explicit permission failures.
    public static func classify(errno code: Int32) -> FullDiskAccessProbeResult {
        switch code {
        case 0:
            return .accessible
        case EACCES, EPERM:
            return .permissionDenied
        default:
            return .indeterminate
        }
    }

    /// A missing per-user sentinel must not mask an actual successful access
    /// check at another protected location. Neither missing nor I/O failure is
    /// evidence of access. This still does not inspect the macOS TCC switch.
    public static func classifyProbeResults(_ errorCodes: [Int32]) -> FullDiskAccessProbeResult {
        if errorCodes.contains(0) { return .accessible }
        if errorCodes.contains(EACCES) || errorCodes.contains(EPERM) { return .permissionDenied }
        return .indeterminate
    }

    /// Convenience for adapters that receive Foundation errors. Missing files
    /// and unrelated I/O failures remain indeterminate rather than being
    /// misreported as a denied Full Disk Access grant.
    public static func classify(error: Error?) -> FullDiskAccessProbeResult {
        guard let error else { return .accessible }
        let cocoaError = error as NSError
        if cocoaError.domain == NSPOSIXErrorDomain {
            return classify(errno: Int32(cocoaError.code))
        }
        if cocoaError.domain == NSCocoaErrorDomain,
           cocoaError.code == CocoaError.Code.fileReadNoPermission.rawValue {
            return .permissionDenied
        }
        return .indeterminate
    }
}

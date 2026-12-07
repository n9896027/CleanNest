import Foundation

/// Hardcoded, non-configurable privacy denylist for path-based read-only scanners.
///
/// Any path component matching a denied pattern—either lexically on the standardized
/// path or after resolving symlinks—causes `isDenied(_:)` to return `true`.
public enum PrivacyPathDenylist {
    private static let deniedExactDirectoryNames: Set<String> = [
        ".secrets",
        ".ssh",
        ".gnupg",
        ".aws"
    ]

    /// Returns `true` if any component of `url.standardizedFileURL`,
    /// `url.resolvingSymlinksInPath()`, or a direct symlink destination matches
    /// the hardcoded privacy denylist (case-insensitive).
    public static func isDenied(_ url: URL) -> Bool {
        let standardized = url.standardizedFileURL
        if hasDeniedComponent(standardized.pathComponents) {
            return true
        }

        let resolved = standardized.resolvingSymlinksInPath().standardizedFileURL
        if hasDeniedComponent(resolved.pathComponents) {
            return true
        }

        // Also inspect raw symlink destination when the target does not exist
        // (dangling symlink), since `resolvingSymlinksInPath()` cannot follow
        // a broken leaf target.
        if let rawDestination = try? FileManager.default.destinationOfSymbolicLink(atPath: standardized.path) {
            let destinationComponents = rawDestination.split(separator: "/").map(String.init)
            if hasDeniedComponent(destinationComponents) {
                return true
            }
            let baseDir = standardized.deletingLastPathComponent()
            let combined = URL(fileURLWithPath: rawDestination, relativeTo: baseDir).standardizedFileURL
            if hasDeniedComponent(combined.pathComponents) {
                return true
            }
        }

        return false
    }

    private static func hasDeniedComponent(_ components: [String]) -> Bool {
        for component in components {
            if isDeniedComponent(component) {
                return true
            }
        }
        return false
    }

    private static func isDeniedComponent(_ component: String) -> Bool {
        let lower = component.lowercased()
        if lower.isEmpty || lower == "/" || lower == "." || lower == ".." {
            return false
        }
        if lower.hasPrefix(".env") {
            return true
        }
        if deniedExactDirectoryNames.contains(lower) {
            return true
        }
        if lower.contains("vault") {
            return true
        }
        return false
    }
}

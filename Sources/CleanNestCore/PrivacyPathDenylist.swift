import Darwin
import Foundation

/// Hardcoded, non-configurable privacy denylist for path-based read-only scanners.
///
/// Any path component matching a denied pattern—lexically on the raw/standardized
/// path, along any intermediate symlink target (including `link/../...` traversal
/// and multi-hop/dangling symlinks), or on symlink cycle/hop-limit exhaustion—causes
/// `isDenied(_:)` to fail closed and return `true`.
public enum PrivacyPathDenylist {
    private static let maximumSymlinkHops = 16
    private static let maximumResolutionSteps = 4_096

    private static let deniedExactDirectoryNames: Set<String> = [
        ".secrets",
        ".ssh",
        ".gnupg",
        ".aws"
    ]

    /// Returns `true` if any raw, standardized, resolved, or stepwise-expanded
    /// symlink component matches the hardcoded privacy denylist (case-insensitive),
    /// or if symlink resolution exceeds `maximumSymlinkHops` / fails closed.
    public static func isDenied(_ url: URL) -> Bool {
        // 1. Inspect raw uncollapsed path components first (before any `..` folding).
        if hasDeniedComponent(rawPathComponents(url.path)) {
            return true
        }
        if hasDeniedComponent(url.pathComponents) {
            return true
        }

        // 2. Inspect symlink-resolved (before lexical folding) and standardized components.
        let resolvedRaw = url.resolvingSymlinksInPath()
        if hasDeniedComponent(rawPathComponents(resolvedRaw.path)) {
            return true
        }
        if hasDeniedComponent(resolvedRaw.pathComponents) {
            return true
        }

        let standardized = url.standardizedFileURL
        if hasDeniedComponent(standardized.pathComponents) {
            return true
        }

        // 3. Stepwise bounded prefix symlink resolution: catches `link/../id_rsa`,
        //    broken intermediate directory symlinks, multi-hop dangling symlinks,
        //    and symlink cycles (fail-closed on hop/step exhaustion or readlink failure).
        let stepwisePath = url.path.hasPrefix("/") ? url.path : url.absoluteURL.path
        return hasDeniedComponentDuringStepwiseResolution(stepwisePath)
    }

    private static func hasDeniedComponentDuringStepwiseResolution(_ rawPath: String) -> Bool {
        guard !rawPath.isEmpty else { return false }

        var pending = rawPathComponents(rawPath)
        var resolved: [String] = []
        var symlinkHops = 0
        var steps = 0

        while !pending.isEmpty {
            steps += 1
            if steps > maximumResolutionSteps {
                // Fail closed on pathological path expansion.
                return true
            }

            let component = pending.removeFirst()
            if component.isEmpty || component == "." {
                continue
            }
            if isDeniedComponent(component) {
                return true
            }
            if component == ".." {
                if !resolved.isEmpty {
                    resolved.removeLast()
                }
                continue
            }

            let candidatePath = buildPOSIXPath(resolved, appending: component)
            var st = stat()
            let lstatResult = candidatePath.withCString { Darwin.lstat($0, &st) }

            if lstatResult == 0, (st.st_mode & S_IFMT) == S_IFLNK {
                symlinkHops += 1
                if symlinkHops > maximumSymlinkHops {
                    // Fail closed on symlink cycles or excessive hop depth.
                    return true
                }

                guard let target = readSymbolicLinkTarget(atPath: candidatePath) else {
                    // Fail closed if symlink target cannot be read.
                    return true
                }

                let targetComponents = rawPathComponents(target)
                if hasDeniedComponent(targetComponents) {
                    return true
                }

                if target.hasPrefix("/") {
                    resolved.removeAll(keepingCapacity: true)
                }
                // Prepend target components so subsequent `..` or child segments
                // resolve against the real symlink destination rather than lexically.
                pending.insert(contentsOf: targetComponents, at: 0)
                continue
            }

            resolved.append(component)
        }

        return hasDeniedComponent(resolved)
    }

    private static func buildPOSIXPath(_ components: [String], appending leaf: String) -> String {
        if components.isEmpty {
            return "/\(leaf)"
        }
        return "/\(components.joined(separator: "/"))/\(leaf)"
    }

    private static func readSymbolicLinkTarget(atPath path: String) -> String? {
        let bufferSize = Int(PATH_MAX) + 1
        var buffer = [CChar](repeating: 0, count: bufferSize)
        let length = path.withCString { cPath in
            buffer.withUnsafeMutableBufferPointer { ptr -> ssize_t in
                guard let base = ptr.baseAddress else { return -1 }
                return Darwin.readlink(cPath, base, bufferSize - 1)
            }
        }
        guard length >= 0, length < bufferSize else {
            return nil
        }
        buffer[length] = 0
        return String(cString: buffer)
    }

    private static func rawPathComponents(_ path: String) -> [String] {
        path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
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

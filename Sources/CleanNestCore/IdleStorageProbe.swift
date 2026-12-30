import Darwin
import Foundation

/// A nil table means activity could not be ruled out. Capture once per scan,
/// even when many worktrees and toolchain revisions share the same volume.
public typealias StorageOpenFileProbe = @Sendable () async -> [String]?

public enum IdleStorageProbe {
    public static func openPaths() async -> [String]? {
        let outcome = await ReadOnlyGitSubprocess.run(
            executablePath: "/usr/sbin/lsof",
            arguments: ["-nP", "-a", "-u", String(getuid()), "-F0pn"],
            timeout: 5, maximumStdoutBytes: 16 * 1_048_576
        )
        guard case let .succeeded(data, errors) = outcome, errors.isEmpty else { return nil }
        return parseOpenPaths(data)
    }

    static func parseOpenPaths(_ data: Data) -> [String]? {
        guard let output = String(data: data, encoding: .utf8) else { return nil }
        // With -F0 the process and file record separators are still LF.
        // A newline embedded in a path is data, not a record boundary.
        let paths = output.split(separator: "\0").compactMap { raw -> String? in
            let field = raw.drop(while: { $0 == "\n" })
            guard field.hasPrefix("n/") else { return nil }
            return String(field.dropFirst())
        }
        return paths.isEmpty ? nil : paths
    }

    public static func containsOpenFile(_ paths: [String], under root: URL) -> Bool {
        containsOpenFile(paths, matchingPath: root.path)
    }

    public static func containsOpenFile(_ paths: [String], matchingPath rawPath: String) -> Bool {
        let targets = ProPreferenceLedger.equivalentCanonicalPaths(rawPath)
        guard !targets.isEmpty else { return false }
        return paths.contains { rawOpen in
            let candidate = systemPath(CleanNestPath.fastNormalized(rawOpen))
            return targets.contains { target in
                candidate == target || candidate.hasPrefix(target + "/")
            }
        }
    }

    // macOS reports /var, /tmp, and /etc with or without the system /private alias.
    public static func systemPath(_ path: String) -> String {
        let trimmed: String
        if path.count > 1 && path.hasSuffix("/") {
            trimmed = String(path.dropLast())
        } else {
            trimmed = path
        }
        for prefix in ["/var", "/tmp", "/etc"] {
            if trimmed == prefix || trimmed.hasPrefix(prefix + "/") {
                return "/private" + trimmed
            }
        }
        return trimmed
    }

    static func info(_ url: URL) -> stat? {
        var value = stat()
        return lstat(url.path, &value) == 0 ? value : nil
    }

    static func isDirectory(_ url: URL) -> Bool {
        guard let value = info(url) else { return false }
        return value.st_mode & S_IFMT == S_IFDIR
    }

    /// Check the ancestors too. In particular, a symlink at a workspace
    /// collection boundary must not let discovery enumerate another tree.
    static func validRoot(_ url: URL) -> Bool {
        guard url.isFileURL, url.path != "/", !url.pathComponents.contains("..") else { return false }
        var current = URL(fileURLWithPath: "/", isDirectory: true)
        for component in systemPath(url.path).split(separator: "/") {
            current.appendPathComponent(String(component), isDirectory: true)
            guard isDirectory(current) else { return false }
        }
        return !PrivacyPathDenylist.isDenied(url)
    }

    static func modified(_ info: stat) -> Date {
        Date(timeIntervalSince1970: Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9)
    }

    static func isBuildLock(_ name: String) -> Bool {
        [".lock", "build.lock", ".build.lock", "build.db-journal", "build.db-wal",
         "index.lock", "singletonlock", ".cargo-lock", "lock"].contains(name.lowercased())
    }

    enum Visit { case descend, skip, stop }

    /// A partial traversal cannot prove idleness or absence of references.
    static func walk(
        _ root: URL, remaining: inout Int, maxDepth: Int = 64,
        visit: (URL, stat) -> Visit
    ) -> Bool {
        guard let base = info(root), base.st_mode & S_IFMT == S_IFDIR else { return false }
        var pending = [(root, 0)]
        while let (directory, depth) = pending.popLast() {
            guard !Task.isCancelled, depth <= maxDepth, isDirectory(directory),
                  let children = try? FileManager.default.contentsOfDirectory(atPath: directory.path),
                  children.count <= remaining else { return false }
            remaining -= children.count
            for name in children.sorted() {
                let child = directory.appendingPathComponent(name, isDirectory: false)
                guard let value = info(child), value.st_dev == base.st_dev else { return false }
                switch visit(child, value) {
                case .stop: return false
                case .skip: continue
                case .descend:
                    if value.st_mode & S_IFMT == S_IFDIR { pending.append((child, depth + 1)) }
                }
            }
        }
        return true
    }
}

struct StorageFileID: Hashable, Sendable {
    let device: dev_t
    let inode: ino_t

    init(_ info: stat) {
        device = info.st_dev
        inode = info.st_ino
    }
}

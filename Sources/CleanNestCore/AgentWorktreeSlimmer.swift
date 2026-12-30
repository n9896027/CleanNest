import Darwin
import Foundation

/// Evidence for the read-only advisor. Directories are never converted to
/// executable CleanupCandidates or passed to a recursive removal operation.
public struct WorktreeArtifact: Codable, Equatable, Sendable {
    public let worktree: URL
    public let directory: URL
    public let allocatedBytes: Int64
    public init(worktree: URL, directory: URL, allocatedBytes: Int64) {
        self.worktree = worktree
        self.directory = directory
        self.allocatedBytes = max(0, allocatedBytes)
    }

    public var kind: String { directory.lastPathComponent }
    public var tier: SpaceSavingTier {
        switch kind {
        case "dist", "out": return .reviewableAssets
        case ".venv", "venv": return .accountingDisclosure
        default: return .safeRebuildable
        }
    }
}

public struct AgentWorktreeSlimmer: Sendable {
    private let roots: [URL]
    private let repositories: [URL]
    private let idleInterval: TimeInterval
    private let openFileProbe: StorageOpenFileProbe
    /// Shared read-only manifest anchor table used identically by `AgentWorktreeSlimmer`
    /// and `SafePathPolicy` (`.staleWorktree` target resolution and restore verification).
    public static let manifestRules: [String: [String]] = [
        "target": ["Cargo.toml"],
        ".build": ["Package.swift"],
        "node_modules": ["package.json"],
        ".next": ["package.json"],
        ".turbo": ["package.json", "turbo.json"],
        ".parcel-cache": ["package.json"],
        "dist": ["package.json", "pyproject.toml", "Cargo.toml"],
        "out": ["package.json", "pyproject.toml", "Cargo.toml", "Package.swift"],
        "__pycache__": ["pyproject.toml", "requirements.txt", "setup.py", "setup.cfg"],
        ".pytest_cache": ["pyproject.toml", "requirements.txt", "setup.py", "setup.cfg", "pytest.ini"],
        ".venv": ["pyproject.toml", "requirements.txt"],
        "venv": ["pyproject.toml", "requirements.txt"]
    ]

    /// Walks upward from `parentDirectory` up to and including `worktreeRoot`, checking
    /// whether any directory on disk contains a regular (non-symlink) manifest file matching
    /// `manifestRules[name]`.
    public static func hasAnchoredManifest(
        forArtifactDirectoryName name: String,
        startingAt parentDirectory: URL,
        boundedBy worktreeRoot: URL
    ) -> Bool {
        guard let anchors = manifestRules[name] else { return false }
        let canonicalBound = worktreeRoot.resolvingSymlinksInPath().standardizedFileURL
        let canonicalParent = parentDirectory.resolvingSymlinksInPath().standardizedFileURL
        guard canonicalParent.path == canonicalBound.path
                || canonicalParent.path.hasPrefix(canonicalBound.path + "/") else {
            return false
        }
        var folder = canonicalParent
        while true {
            if anchors.contains(where: { manifest in
                guard let marker = IdleStorageProbe.info(folder.appendingPathComponent(manifest, isDirectory: false))
                else { return false }
                return (marker.st_mode & S_IFMT) == S_IFREG
            }) {
                return true
            }
            if folder.path == canonicalBound.path || folder.path == "/" { break }
            let next = folder.deletingLastPathComponent().standardizedFileURL
            if next.path == folder.path { break }
            folder = next
        }
        return false
    }

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        workspaceRoots: [URL]? = nil, repositoryRoots: [URL] = [],
        idleInterval: TimeInterval = 6 * 3600,
        openFileProbe: @escaping StorageOpenFileProbe = { await IdleStorageProbe.openPaths() }
    ) {
        roots = workspaceRoots ?? ["orca/workspaces", ".orca/workspace", ".codex/worktrees", ".cursor/worktrees"]
            .map { homeDirectory.appendingPathComponent($0, isDirectory: true) }
        repositories = repositoryRoots
        self.idleInterval = max(0, idleInterval)
        self.openFileProbe = openFileProbe
    }

    public func scan(now: Date = Date()) async -> [WorktreeArtifact] {
        var discovered = Set<String>()
        var budget = 4096
        for root in roots where IdleStorageProbe.validRoot(root) {
            if Self.hasGitMarker(root) {
                discovered.insert(root.path)
                continue
            }
            _ = IdleStorageProbe.walk(root, remaining: &budget, maxDepth: 3) { url, info in
                guard info.st_mode & S_IFMT == S_IFDIR, !url.lastPathComponent.hasPrefix("."),
                      Self.manifestRules[url.lastPathComponent] == nil else { return .skip }
                if Self.hasGitMarker(url) {
                    discovered.insert(url.path)
                    return .skip
                }
                return url.pathComponents.count - root.pathComponents.count < 3 ? .descend : .skip
            }
        }
        for repository in repositories where IdleStorageProbe.validRoot(repository) && Self.hasGitMarker(repository) {
            guard let output = await Self.git(repository, ["worktree", "list", "--porcelain", "-z"]) else { continue }
            // The first record is the primary checkout. Locked, bare and
            // prunable records do not establish a usable linked checkout.
            for record in output.components(separatedBy: "\0\0").dropFirst() {
                let fields = record.split(separator: "\0")
                guard let first = fields.first, first.hasPrefix("worktree "),
                      !fields.contains(where: { $0.hasPrefix("locked") || $0.hasPrefix("prunable") || $0 == "bare" })
                else { continue }
                let path = String(first.dropFirst("worktree ".count))
                guard path.hasPrefix("/") else { continue }
                let linked = URL(fileURLWithPath: path, isDirectory: true)
                if IdleStorageProbe.validRoot(linked), Self.hasGitMarker(linked),
                   !discovered.contains(where: { IdleStorageProbe.systemPath($0) == IdleStorageProbe.systemPath(path) }) {
                    discovered.insert(path)
                }
            }
        }
        guard !discovered.isEmpty, let openPaths = await openFileProbe() else { return [] }
        let cutoff = now.addingTimeInterval(-idleInterval)
        var results: [WorktreeArtifact] = []
        var remaining = 1_000_000
        for path in discovered.sorted() {
            if Task.isCancelled || remaining <= 0 { break }
            let root = URL(fileURLWithPath: path, isDirectory: true)
            guard !IdleStorageProbe.containsOpenFile(openPaths, under: root),
                  let base = IdleStorageProbe.info(root), IdleStorageProbe.modified(base) <= cutoff,
                  let raw = await Self.git(root, ["rev-parse", "--absolute-git-dir"]),
                  raw.hasPrefix("/") else { continue }
            let metadata = URL(fileURLWithPath: raw.trimmingCharacters(in: .newlines), isDirectory: true)
            guard IdleStorageProbe.validRoot(metadata),
                  !IdleStorageProbe.containsOpenFile(openPaths, under: metadata),
                  Self.idleMetadata(metadata, cutoff: cutoff) else { continue }
            let observed = Self.measure(root, cutoff: cutoff, remaining: &remaining)
            guard !observed.isEmpty else { continue }
            // An ignored directory may still contain tracked paths. Check
            // both the index and unignored untracked files, without a status
            // refresh or executing clean/smudge filters.
            let relative = observed.map { String($0.directory.path.dropFirst(path.count + 1)) }
            guard let output = await Self.git(root, ["ls-files", "-z", "--cached", "--others", "--exclude-standard", "--"] + relative),
                  Self.idleMetadata(metadata, cutoff: cutoff) else { continue }
            let protected = output.split(separator: "\0")
            for (item, name) in zip(observed, relative) {
                if !protected.contains(where: { $0 == name || $0.hasPrefix(name + "/") }) {
                    results.append(item)
                }
            }
        }
        return results.sorted { $0.directory.path < $1.directory.path }
    }

    private static func hasGitMarker(_ root: URL) -> Bool {
        guard !root.pathComponents.contains(where: { $0.lowercased() == ".git" }) else { return false }
        guard let value = IdleStorageProbe.info(root.appendingPathComponent(".git", isDirectory: false)) else { return false }
        return [S_IFDIR, S_IFREG].contains(value.st_mode & S_IFMT)
    }

    private static func git(_ root: URL, _ args: [String]) async -> String? {
        guard let path = ProjectArtifactScanner.validatedReadOnlyGitRepositoryPath(root) else { return nil }
        let outcome = await ReadOnlyGitSubprocess.run(
            executablePath: ProjectArtifactScanner.gitExecutablePath,
            arguments: ProjectArtifactScanner.hardenedReadOnlyGitArgumentsPrefix + [
                "--literal-pathspecs", "-c", "core.excludesFile=/dev/null", "-C", path
            ] + args,
            timeout: 2, maximumStdoutBytes: 1_048_576
        )
        guard case let .succeeded(data, errors) = outcome, errors.isEmpty else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func idleMetadata(_ directory: URL, cutoff: Date) -> Bool {
        guard let root = IdleStorageProbe.info(directory), IdleStorageProbe.modified(root) <= cutoff,
              let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return false }
        return names.allSatisfy { name in
            guard !name.hasSuffix(".lock"), name != "locked",
                  let value = IdleStorageProbe.info(directory.appendingPathComponent(name, isDirectory: false))
            else { return false }
            return IdleStorageProbe.modified(value) <= cutoff
        }
    }

    private static func measure(_ root: URL, cutoff: Date, remaining: inout Int) -> [WorktreeArtifact] {
        var sizes: [URL: Int64] = [:]
        var excluded = Set<URL>()
        var owners: [String: URL] = [:]
        let complete = IdleStorageProbe.walk(root, remaining: &remaining) { url, info in
            let name = url.lastPathComponent
            let parent = url.deletingLastPathComponent()
            guard IdleStorageProbe.modified(info) <= cutoff, !IdleStorageProbe.isBuildLock(name) else { return .stop }
            let owner = owners[parent.path]
            if name.lowercased() == ".git" {
                if parent.path != root.path { return .stop }
                return .skip
            }
            if [".ssh", ".aws", ".secrets", ".gnupg"].contains(name.lowercased()) { return .stop }
            if let owner {
                if isProtected(url, in: owner) { excluded.insert(owner) }
                switch info.st_mode & S_IFMT {
                case S_IFDIR: owners[url.path] = owner
                case S_IFREG:
                    // Removing a link alone may reclaim no space.
                    if info.st_nlink == 1 { sizes[owner, default: 0] += Int64(info.st_blocks) * 512 }
                case S_IFLNK: break
                default: excluded.insert(owner)
                }
            } else if info.st_mode & S_IFMT == S_IFDIR,
                      Self.hasAnchoredManifest(
                          forArtifactDirectoryName: name,
                          startingAt: parent,
                          boundedBy: root
                      ) {
                owners[url.path] = url
            }
            return .descend
        }
        guard complete else { return [] }
        return sizes.compactMap { url, bytes in
            guard bytes > 0, !excluded.contains(url) else { return nil }
            return WorktreeArtifact(worktree: root, directory: url, allocatedBytes: bytes)
        }
    }

    private static func isProtected(_ url: URL, in owner: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        let ext = url.pathExtension.lowercased()
        if name == ".env" || name.hasPrefix(".env.") ||
            [".npmrc", "auth.json", ".gitmodules"].contains(name) ||
            ["pem", "key", "p12", "pfx"].contains(ext) {
            return true
        }

        // Git separately vetoes tracked and unignored paths. Only exempt compiler
        // output and known metadata inside deterministic cache trees.
        let kind = owner.lastPathComponent
        if kind != "dist" && kind != "out" {
            if url.deletingLastPathComponent().path != owner.path { return false }
            switch (kind, name) {
            case (_, ".gitignore"), (".pytest_cache", "readme.md"),
                 ("node_modules", ".modules.yaml"), ("node_modules", ".package-lock.json"),
                 ("node_modules", ".yarn-integrity"), (".build", "debug.yaml"),
                 (".build", "release.yaml"), (".next", "package.json"):
                return false
            default: break
            }
        }

        return ["rs", "swift", "py", "go", "c", "cpp", "h", "m", "java", "kt", "ts", "tsx", "jsx",
                "sh", "zsh", "rb", "php", "lua", "md", "txt", "toml", "ini", "conf", "yaml", "yml", "plist"].contains(ext)
            || [".gitignore", ".package-lock.json", ".yarn-integrity", "config.json", "package.json",
                "cargo.lock", "package.resolved", "makefile", "dockerfile"].contains(name)
    }
}

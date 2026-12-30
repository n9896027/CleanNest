import Darwin
import Foundation
import Security

public enum SafePathError: LocalizedError, Equatable {
    case missing
    case symbolicLink
    case protectedPath
    case outsideAllowedRoots
    case invalidApplication
    case currentApplication
    case applicationChanged

    public var errorDescription: String? {
        switch self {
        case .missing: return "目标已经不存在。"
        case .symbolicLink: return "为避免越过安全边界，符号链接不会被处理。"
        case .protectedPath: return "该路径受到保护，不能清理。"
        case .outsideAllowedRoots: return "该路径不在 CleanNest 允许的清理范围内。"
        case .invalidApplication: return "只能卸载 Applications 目录中的 .app。"
        case .currentApplication: return "CleanNest 不能在运行时卸载自身。"
        case .applicationChanged: return "App 在扫描后发生了变化。为避免卸载错误目标，本次操作已停止。"
        }
    }
}

public struct ApplicationFileIdentity: Hashable, Sendable {
    public let deviceID: UInt64
    public let fileID: UInt64
    public let ownerUserID: UInt32

    public init(deviceID: UInt64, fileID: UInt64, ownerUserID: UInt32) {
        self.deviceID = deviceID
        self.fileID = fileID
        self.ownerUserID = ownerUserID
    }

    public static func capture(
        at target: URL,
        fileManager: FileManager = .default
    ) throws -> ApplicationFileIdentity {
        let attributes = try fileManager.attributesOfItem(atPath: target.path)
        guard attributes[.type] as? FileAttributeType == .typeDirectory,
              let deviceID = (attributes[.systemNumber] as? NSNumber)?.uint64Value,
              let fileID = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value,
              let ownerUserID = (attributes[.ownerAccountID] as? NSNumber)?.uint32Value else {
            throw SafePathError.invalidApplication
        }
        return ApplicationFileIdentity(
            deviceID: deviceID,
            fileID: fileID,
            ownerUserID: ownerUserID
        )
    }
}

public enum ApplicationRemovalRequirement: String, Equatable, Sendable {
    case standard
    case administratorAuthentication
}

public struct ApplicationTrashRequest: Sendable {
    public let source: URL
    public let expectedIdentity: ApplicationFileIdentity
    public let expectedBundleIdentifier: String?
    public let trashDirectory: URL

    public init(
        source: URL,
        expectedIdentity: ApplicationFileIdentity,
        expectedBundleIdentifier: String?,
        trashDirectory: URL
    ) {
        self.source = source.standardizedFileURL
        self.expectedIdentity = expectedIdentity
        self.expectedBundleIdentifier = expectedBundleIdentifier
        self.trashDirectory = trashDirectory.standardizedFileURL
    }
}

private enum ApplicationMovePermissionProbeSystem {
    static func canMoveWithoutAuthorization(
        source: URL,
        trashDirectory: URL
    ) -> Bool {
        let sourceParent = source.standardizedFileURL.deletingLastPathComponent()
        let destinationAnchor = FileManager.default.fileExists(atPath: trashDirectory.path)
            ? trashDirectory.standardizedFileURL
            : trashDirectory.standardizedFileURL.deletingLastPathComponent()

        guard access(sourceParent.path, W_OK | X_OK) == 0,
              access(destinationAnchor.path, W_OK | X_OK) == 0,
              let sourceDevice = deviceID(at: sourceParent),
              let destinationDevice = deviceID(at: destinationAnchor) else {
            return false
        }
        return sourceDevice == destinationDevice
    }

    private static func deviceID(at url: URL) -> UInt64? {
        CleanNestPOSIX.deviceID(atPath: url.path)
    }
}

public struct ProjectArtifactManifestRule: Equatable, Hashable, Sendable {
    public enum ManifestRequirement: Equatable, Hashable, Sendable {
        case exactAny([String])
        case prefix(String)

        public func matchingFilename(in regularFiles: Set<String>) -> String? {
            switch self {
            case .exactAny(let names):
                return names.first(where: { regularFiles.contains($0) })
            case .prefix(let prefix):
                return regularFiles.filter { $0.hasPrefix(prefix) }.sorted().first
            }
        }
    }

    public let artifactDirectoryName: String
    public let ecosystem: ProjectArtifactEcosystem
    public let manifestRequirement: ManifestRequirement

    public init(
        artifactDirectoryName: String,
        ecosystem: ProjectArtifactEcosystem,
        manifestRequirement: ManifestRequirement
    ) {
        self.artifactDirectoryName = artifactDirectoryName
        self.ecosystem = ecosystem
        self.manifestRequirement = manifestRequirement
    }

    /// Canonical, immutable manifest-anchored build-artifact pairings shared by
    /// both `ProjectArtifactScanner` and `SafePathPolicy`.
    public static let allRules: [ProjectArtifactManifestRule] = [
        ProjectArtifactManifestRule(
            artifactDirectoryName: "node_modules",
            ecosystem: .node,
            manifestRequirement: .exactAny(["package.json"])
        ),
        ProjectArtifactManifestRule(
            artifactDirectoryName: ".next",
            ecosystem: .node,
            manifestRequirement: .exactAny(["package.json"])
        ),
        ProjectArtifactManifestRule(
            artifactDirectoryName: "dist",
            ecosystem: .node,
            manifestRequirement: .exactAny(["package.json"])
        ),
        ProjectArtifactManifestRule(
            artifactDirectoryName: "target",
            ecosystem: .rust,
            manifestRequirement: .exactAny(["Cargo.toml"])
        ),
        ProjectArtifactManifestRule(
            artifactDirectoryName: ".build",
            ecosystem: .swift,
            manifestRequirement: .exactAny(["Package.swift"])
        ),
        ProjectArtifactManifestRule(
            artifactDirectoryName: ".venv",
            ecosystem: .python,
            manifestRequirement: .exactAny(["pyproject.toml", "requirements.txt"])
        ),
        ProjectArtifactManifestRule(
            artifactDirectoryName: "__pycache__",
            ecosystem: .python,
            manifestRequirement: .exactAny(["pyproject.toml", "requirements.txt"])
        ),
        ProjectArtifactManifestRule(
            artifactDirectoryName: "build",
            ecosystem: .gradle,
            manifestRequirement: .prefix("build.gradle")
        ),
        ProjectArtifactManifestRule(
            artifactDirectoryName: ".gradle",
            ecosystem: .gradle,
            manifestRequirement: .prefix("build.gradle")
        )
    ]

    public static let artifactDirectoryNames: Set<String> = Set(allRules.map(\.artifactDirectoryName))

    public static func rule(forArtifactDirectoryName name: String) -> ProjectArtifactManifestRule? {
        allRules.first { $0.artifactDirectoryName == name }
    }

    /// Verifies directly on disk that `projectRoot` contains a real, non-symlink
    /// regular file matching this rule's manifest requirement.
    public func matchingManifestOnDisk(in projectRoot: URL) -> String? {
        let direct = FileTree.directChildren(of: projectRoot, includingHidden: true)
        var regularFiles = Set<String>()
        for child in direct {
            var info = stat()
            guard child.path.withCString({ lstat($0, &info) }) == 0,
                  (info.st_mode & S_IFMT) == S_IFREG else {
                continue
            }
            regularFiles.insert(child.lastPathComponent)
        }
        return manifestRequirement.matchingFilename(in: regularFiles)
    }
}

public struct SafePathPolicy: Sendable {
    public let homeDirectory: URL
    public let systemApplicationsDirectory: URL
    public let optedInWorkspaceRoots: [URL]
    private let protectedApplicationPaths: Set<String>

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        systemApplicationsDirectory: URL = URL(fileURLWithPath: "/Applications", isDirectory: true),
        protectedApplicationURLs: [URL]? = nil,
        optedInWorkspaceRoots: [URL] = []
    ) {
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.systemApplicationsDirectory = systemApplicationsDirectory.standardizedFileURL
        let home = self.homeDirectory
        self.optedInWorkspaceRoots = optedInWorkspaceRoots
            .map(\.standardizedFileURL)
            .filter { Self.isAllowedWorkspaceRoot($0, homeDirectory: home) }
        let protectedURLs: [URL]
        if let protectedApplicationURLs {
            protectedURLs = protectedApplicationURLs
        } else if Bundle.main.bundleURL.pathExtension.lowercased() == "app" {
            protectedURLs = [Bundle.main.bundleURL]
        } else {
            protectedURLs = []
        }
        self.protectedApplicationPaths = Set(
            protectedURLs.map { $0.resolvingSymlinksInPath().standardizedFileURL.path }
        )
    }

    /// Opt-in workspace roots must be real, readable non-symlink directories and
    /// may never point at `/`, `/System`, `/Library`, `/Applications`, `/Users`,
    /// `/Volumes`, the entire Home directory, or `~/Library`.
    public static func isAllowedWorkspaceRoot(
        _ url: URL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Bool {
        let standardized = url.standardizedFileURL
        var info = stat()
        guard standardized.path.withCString({ lstat($0, &info) }) == 0 else { return false }
        let fileType = info.st_mode & S_IFMT
        guard fileType == S_IFDIR else { return false }
        guard let dir = opendir(standardized.path) else { return false }
        closedir(dir)

        let resolved = standardized.resolvingSymlinksInPath().standardizedFileURL.path
        let resolvedHome = homeDirectory.resolvingSymlinksInPath().standardizedFileURL.path
        let forbiddenExact: Set<String> = [
            "/",
            "/System",
            "/Library",
            "/Applications",
            "/Users",
            "/Volumes",
            "/private",
            "/private/var",
            "/usr",
            "/bin",
            "/sbin",
            "/etc",
            resolvedHome,
            resolvedHome + "/Library",
            resolvedHome + "/.Trash"
        ]
        if forbiddenExact.contains(resolved) { return false }
        if resolved.hasPrefix("/System/") || resolved.hasPrefix("/Library/") { return false }
        // Refuse any ancestor of Home (e.g. /Users or /)
        if resolvedHome.hasPrefix(resolved + "/") { return false }
        return true
    }

    public var cleanupRoots: [URL] {
        [
            homeDirectory.appendingPathComponent("Library/Caches", isDirectory: true),
            homeDirectory.appendingPathComponent("Library/Caches/org.swift.swiftpm", isDirectory: true),
            homeDirectory.appendingPathComponent("Library/Caches/Yarn", isDirectory: true),
            homeDirectory.appendingPathComponent("Library/Logs", isDirectory: true),
            homeDirectory.appendingPathComponent("Library/Developer/Xcode/DerivedData", isDirectory: true),
            homeDirectory.appendingPathComponent("Library/Developer/Xcode/iOS DeviceSupport", isDirectory: true),
            homeDirectory.appendingPathComponent("Library/Developer/Xcode/watchOS DeviceSupport", isDirectory: true),
            homeDirectory.appendingPathComponent("Library/Developer/Xcode/tvOS DeviceSupport", isDirectory: true),
            homeDirectory.appendingPathComponent("Library/Developer/Xcode/Archives", isDirectory: true),
            homeDirectory.appendingPathComponent("Library/Application Support", isDirectory: true),
            homeDirectory.appendingPathComponent("Library/Containers", isDirectory: true),
            homeDirectory.appendingPathComponent("Library/Group Containers", isDirectory: true),
            homeDirectory.appendingPathComponent("Library/HTTPStorages", isDirectory: true),
            homeDirectory.appendingPathComponent("Library/Preferences", isDirectory: true),
            homeDirectory.appendingPathComponent("Library/Saved Application State", isDirectory: true),
            homeDirectory.appendingPathComponent("Library/WebKit", isDirectory: true),
            homeDirectory.appendingPathComponent("Downloads", isDirectory: true),
            homeDirectory.appendingPathComponent(".npm/_cacache", isDirectory: true),
            homeDirectory.appendingPathComponent(".cache/pip", isDirectory: true),
            homeDirectory.appendingPathComponent(".cargo/registry/cache", isDirectory: true),
            homeDirectory.appendingPathComponent(".bun/install/cache", isDirectory: true)
        ].map(\.standardizedFileURL)
    }

    public var personalFileRoots: [URL] {
        [
            "Desktop",
            "Documents",
            "Downloads",
            "Pictures",
            "Movies",
            "Music"
        ].map { homeDirectory.appendingPathComponent($0, isDirectory: true).standardizedFileURL }
    }

    public func validateCleanupTarget(_ target: URL) throws {
        let resolved = try validatedExistingTarget(target)
        let isStrictDescendant = isStrictDescendant(resolved, of: cleanupRoots)
        guard isStrictDescendant else { throw SafePathError.outsideAllowedRoots }
    }

    public func validateCleanupCandidate(_ candidate: CleanupCandidate) throws {
        if candidate.kind.isWorkspaceProjectArtifact {
            guard candidate.fileIdentity != nil else {
                throw CleanupEvidenceError.targetChanged
            }
            guard let evidence = candidate.projectArtifactEvidence else {
                throw SafePathError.outsideAllowedRoots
            }
            let resolved = try resolvedWorkspaceArtifactTarget(candidate.url)
            let resolvedParent = resolved.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
            let expectedParent = evidence.projectRoot.resolvingSymlinksInPath().standardizedFileURL
            guard resolvedParent == expectedParent,
                  resolved.lastPathComponent == evidence.artifactDirectoryName else {
                throw SafePathError.outsideAllowedRoots
            }
            _ = try CleanupFileIdentity.captureDirectory(at: resolved)
            return
        }

        if candidate.kind == .xcodeArchive {
            guard candidate.fileIdentity != nil else {
                throw CleanupEvidenceError.targetChanged
            }
            guard candidate.xcodeArchiveEvidence != nil else {
                throw SafePathError.outsideAllowedRoots
            }
            let standardized = candidate.url.standardizedFileURL
            guard standardized.pathExtension.lowercased() == "xcarchive" else {
                throw SafePathError.outsideAllowedRoots
            }
            var targetInfo = stat()
            guard standardized.path.withCString({ lstat($0, &targetInfo) }) == 0 else {
                throw SafePathError.missing
            }
            let targetType = targetInfo.st_mode & S_IFMT
            if targetType == S_IFLNK {
                throw SafePathError.symbolicLink
            }
            guard targetType == S_IFDIR else {
                throw SafePathError.outsideAllowedRoots
            }
            let resolved = try validatedExistingTarget(standardized)
            let archivesRoot = homeDirectory
                .appendingPathComponent("Library/Developer/Xcode/Archives", isDirectory: true)
                .resolvingSymlinksInPath()
                .standardizedFileURL
            guard resolved.path.hasPrefix(archivesRoot.path + "/"),
                  resolved.pathExtension.lowercased() == "xcarchive" else {
                throw SafePathError.outsideAllowedRoots
            }
            try ensureNoInternalSymlinks(from: archivesRoot, to: resolved)
            _ = try CleanupFileIdentity.captureDirectory(at: resolved)
            return
        }

        guard candidate.kind.isPersonalFile else {
            try validateCleanupTarget(candidate.url)
            return
        }

        let resolved = try validatedExistingTarget(candidate.url)
        guard isStrictDescendant(resolved, of: personalFileRoots) else {
            throw SafePathError.outsideAllowedRoots
        }
        guard candidate.fileIdentity != nil else {
            throw CleanupEvidenceError.targetChanged
        }
        _ = try CleanupFileIdentity.capture(at: resolved)
    }

    /// Explicit opt-in branch for manifest-anchored workspace build artifacts.
    /// Strictly refuses `.git`, source directories, non-manifest directories,
    /// regular files, symlinks anywhere inside the workspace root, and any path
    /// outside user-authorized `optedInWorkspaceRoots`.
    public func validateWorkspaceArtifactTarget(_ target: URL) throws {
        _ = try resolvedWorkspaceArtifactTarget(target)
    }

    public func resolvedWorkspaceArtifactTarget(_ target: URL) throws -> URL {
        guard !optedInWorkspaceRoots.isEmpty else {
            throw SafePathError.outsideAllowedRoots
        }

        let standardizedTarget = target.standardizedFileURL
        var targetInfo = stat()
        guard standardizedTarget.path.withCString({ lstat($0, &targetInfo) }) == 0 else {
            throw SafePathError.missing
        }
        let targetType = targetInfo.st_mode & S_IFMT
        if targetType == S_IFLNK {
            throw SafePathError.symbolicLink
        }
        guard targetType == S_IFDIR else {
            throw SafePathError.outsideAllowedRoots
        }

        let artifactName = standardizedTarget.lastPathComponent
        if artifactName == ".git" || standardizedTarget.pathComponents.contains(".git") {
            throw SafePathError.protectedPath
        }
        guard let rule = ProjectArtifactManifestRule.rule(forArtifactDirectoryName: artifactName) else {
            throw SafePathError.outsideAllowedRoots
        }

        let resolved = try validatedExistingTarget(standardizedTarget)
        guard resolved.lastPathComponent == artifactName else {
            throw SafePathError.symbolicLink
        }

        guard let matchedCanonicalRoot = matchedOptedInWorkspaceRoot(
            lexicalTarget: standardizedTarget,
            resolvedTarget: resolved
        ) else {
            throw SafePathError.outsideAllowedRoots
        }

        // Verify no symlink exists anywhere between the workspace root and target.
        try ensureNoInternalSymlinks(from: matchedCanonicalRoot, to: resolved)

        let projectRoot = resolved.deletingLastPathComponent()
        guard projectRoot.path == matchedCanonicalRoot.path
                || projectRoot.path.hasPrefix(matchedCanonicalRoot.path + "/") else {
            throw SafePathError.outsideAllowedRoots
        }
        guard rule.matchingManifestOnDisk(in: projectRoot) != nil else {
            throw SafePathError.outsideAllowedRoots
        }
        return resolved
    }

    private func matchedOptedInWorkspaceRoot(
        lexicalTarget: URL,
        resolvedTarget: URL
    ) -> URL? {
        for root in optedInWorkspaceRoots {
            guard Self.isAllowedWorkspaceRoot(root, homeDirectory: homeDirectory) else { continue }
            let canonicalRoot = root.resolvingSymlinksInPath().standardizedFileURL
            guard resolvedTarget.path.hasPrefix(canonicalRoot.path + "/") else { continue }
            // Also verify the lexical target didn't traverse through a symlink
            // under a different prefix that happened to land inside `root`.
            let lexicalRoot = root.standardizedFileURL
            let lexicallyUnderRoot = lexicalTarget.path.hasPrefix(lexicalRoot.path + "/")
                || lexicalTarget.path.hasPrefix(canonicalRoot.path + "/")
            if lexicallyUnderRoot {
                return canonicalRoot
            }
        }
        return nil
    }

    private func ensureNoInternalSymlinks(from canonicalRoot: URL, to target: URL) throws {
        let prefix = canonicalRoot.path + "/"
        guard target.path.hasPrefix(prefix) else {
            throw SafePathError.outsideAllowedRoots
        }
        let relative = String(target.path.dropFirst(prefix.count))
        var cursor = canonicalRoot
        for component in relative.split(separator: "/") {
            cursor.appendPathComponent(String(component), isDirectory: true)
            var info = stat()
            guard cursor.path.withCString({ lstat($0, &info) }) == 0 else {
                throw SafePathError.missing
            }
            if (info.st_mode & S_IFMT) == S_IFLNK {
                throw SafePathError.symbolicLink
            }
        }
    }

    /// Validate and return the canonical path that passed the policy checks.
    /// Mutation must use this URL rather than the caller-supplied one, so the
    /// check and the operation refer to the same filesystem object.
    public func resolvedCleanupTarget(_ target: URL) throws -> URL {
        let resolved = try validatedExistingTarget(target)
        guard isStrictDescendant(resolved, of: cleanupRoots) else {
            throw SafePathError.outsideAllowedRoots
        }
        return resolved
    }

    public func resolvedCleanupCandidateTarget(_ candidate: CleanupCandidate) throws -> URL {
        if candidate.kind.isWorkspaceProjectArtifact {
            return try resolvedWorkspaceArtifactTarget(candidate.url)
        }
        guard candidate.kind.isPersonalFile else {
            return try resolvedCleanupTarget(candidate.url)
        }
        let resolved = try validatedExistingTarget(candidate.url)
        guard isStrictDescendant(resolved, of: personalFileRoots) else {
            throw SafePathError.outsideAllowedRoots
        }
        return resolved
    }

    /// Last-moment check that the canonical path is still a real, in-scope
    /// entry and not a symlink swapped in after validation. This narrows the
    /// TOCTOU window between the policy check and the trash operation.
    public func revalidateBeforeMutation(
        _ target: URL,
        allowWorkspaceArtifact: Bool = false
    ) throws {
        var info = stat()
        guard target.path.withCString({ lstat($0, &info) }) == 0 else {
            throw SafePathError.missing
        }
        guard info.st_mode & S_IFMT != S_IFLNK else {
            throw SafePathError.symbolicLink
        }
        if allowWorkspaceArtifact {
            try validateWorkspaceArtifactTarget(target)
            return
        }
        guard isStrictDescendant(target, of: cleanupRoots + personalFileRoots) else {
            throw SafePathError.outsideAllowedRoots
        }
    }

    private func validatedExistingTarget(_ target: URL) throws -> URL {
        guard FileManager.default.fileExists(atPath: target.path) else { throw SafePathError.missing }
        if (try? target.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
            throw SafePathError.symbolicLink
        }

        let resolved = target.resolvingSymlinksInPath().standardizedFileURL
        let protected = [
            URL(fileURLWithPath: "/"),
            URL(fileURLWithPath: "/System"),
            URL(fileURLWithPath: "/Library"),
            homeDirectory,
            homeDirectory.appendingPathComponent("Library")
        ].map { $0.standardizedFileURL.path }
        guard !protected.contains(resolved.path) else { throw SafePathError.protectedPath }
        return resolved
    }

    private func isStrictDescendant(_ target: URL, of roots: [URL]) -> Bool {
        roots.contains { root in
            let resolvedRoot = root.resolvingSymlinksInPath().standardizedFileURL.path
            return target.path.hasPrefix(resolvedRoot + "/")
        }
    }

    /// Surgical, fail-closed validation for a single Pro Autopilot target routed by domain.
    /// Keeps global `cleanupRoots` narrow and enforces per-domain non-symlink, same-device,
    /// ownership, and manifest/structure boundaries.
    public func resolvedProAutopilotTarget(
        _ target: URL,
        domain: ProAutopilotDomain,
        customDarwinUserRoot: URL? = nil,
        now: Date = Date()
    ) throws -> URL {
        let standardized = target.standardizedFileURL
        guard !standardized.pathComponents.contains(".."),
              !PrivacyPathDenylist.isDenied(standardized) else {
            throw SafePathError.protectedPath
        }

        switch domain {
        case .regenerableCache:
            if (try? resolvedCleanupTarget(standardized)) != nil {
                return try resolvedCleanupTarget(standardized)
            }
            return try resolvedPackageStoreOrphanTarget(standardized)

        case .packageStoreOrphan:
            return try resolvedPackageStoreOrphanTarget(standardized)

        case .codeSignClone:
            return try resolvedCodeSignCloneTarget(standardized, customDarwinUserRoot: customDarwinUserRoot)

        case .deadMLXKVCache:
            return try resolvedDeadMLXKVCacheTarget(standardized)

        case .orphanModelBlob:
            return try resolvedOrphanModelBlobTarget(standardized, now: now)

        case .dormantModelWeight:
            return try resolvedDormantModelWeightTarget(standardized)

        case .coldAgentSession:
            return try resolvedColdAgentSessionTarget(standardized)

        case .orphanedAppSupport:
            return try resolvedOrphanedAppSupportTarget(standardized)

        case .staleWorktree:
            return try resolvedStaleWorktreeArtifactTarget(standardized)

        case .containerVirtualDisk:
            return try resolvedContainerVirtualDiskTarget(standardized)

        case .simulatorRuntime, .largeApplication, .orphanProcessTree, .backgroundAppTurbo:
            throw SafePathError.outsideAllowedRoots
        }
    }

    /// Symmetric fail-closed destination check for `CleanupRestoreService` so every Pro
    /// domain item trashed by `resolvedProAutopilotTarget` can be restored in place without
    /// relaxing arbitrary home-directory protections.
    public func isValidProAutopilotRestoreDestination(
        _ source: URL,
        trashItem: URL,
        customDarwinUserRoot: URL? = nil
    ) -> Bool {
        let standardized = source.standardizedFileURL
        guard !standardized.pathComponents.contains(".."),
              !PrivacyPathDenylist.isDenied(standardized) else {
            return false
        }
        var trashInfo = stat()
        guard trashItem.path.withCString({ Darwin.lstat($0, &trashInfo) }) == 0 else {
            return false
        }
        let trashType = trashInfo.st_mode & S_IFMT
        if trashType == S_IFLNK { return false }

        let parent = standardized.deletingLastPathComponent().standardizedFileURL
        var parentInfo = stat()
        guard parent.path.withCString({ Darwin.lstat($0, &parentInfo) }) == 0,
              (parentInfo.st_mode & S_IFMT) == S_IFDIR else {
            return false
        }
        let resolvedParent = parent.resolvingSymlinksInPath().standardizedFileURL
        guard Self.normalizedRealPOSIXPath(parent) == Self.normalizedRealPOSIXPath(resolvedParent) else {
            return false
        }

        if isValidPackageStoreRestoreDestination(standardized, resolvedParent: resolvedParent, trashType: trashType) {
            return true
        }
        if trashType == S_IFDIR,
           isValidCodeSignCloneRestoreDestination(standardized, customDarwinUserRoot: customDarwinUserRoot) {
            return true
        }
        if trashType == S_IFDIR,
           isValidDeadMLXKVCacheRestoreDestination(standardized, resolvedParent: resolvedParent) {
            return true
        }
        if trashType == S_IFREG,
           isValidHuggingFaceOrphanBlobRestoreDestination(standardized, resolvedParent: resolvedParent) {
            return true
        }
        if (trashType == S_IFDIR || trashType == S_IFREG),
           isValidDormantModelWeightRestoreDestination(standardized, resolvedParent: resolvedParent, trashType: trashType) {
            return true
        }
        if (trashType == S_IFDIR || trashType == S_IFREG),
           isValidColdAgentSessionRestoreDestination(standardized, resolvedParent: resolvedParent) {
            return true
        }
        if trashType == S_IFDIR,
           isValidStaleWorktreeArtifactRestoreDestination(standardized, resolvedParent: resolvedParent) {
            return true
        }
        if trashType == S_IFREG,
           isValidContainerVirtualDiskRestoreDestination(standardized, resolvedParent: resolvedParent) {
            return true
        }
        return false
    }

    // MARK: - Per-Domain Pro Autopilot Validators

    private static let allowedStaleWorktreeNestedCacheSuffixes: [(suffix: String, manifests: [String])] = [
        ("/.turbo/cache", ["package.json", "turbo.json"]),
        ("/.next/cache", ["package.json"]),
        ("/node_modules/.vite", ["package.json"]),
        ("/node_modules/.cache", ["package.json"]),
        ("/.parcel-cache", ["package.json"]),
        ("/.nuxt/.cache", ["package.json"]),
        ("/.angular/cache", ["package.json", "angular.json"])
    ]

    private func homeDeviceAndChain(components: [String]) throws -> (root: URL, device: dev_t) {
        var homeInfo = stat()
        guard homeDirectory.path.withCString({ Darwin.lstat($0, &homeInfo) }) == 0,
              (homeInfo.st_mode & S_IFMT) == S_IFDIR else {
            throw SafePathError.outsideAllowedRoots
        }
        var cursor = homeDirectory
        for component in components {
            cursor.appendPathComponent(component, isDirectory: true)
            var dirInfo = stat()
            guard cursor.path.withCString({ Darwin.lstat($0, &dirInfo) }) == 0 else {
                throw SafePathError.missing
            }
            let fileType = dirInfo.st_mode & S_IFMT
            if fileType == S_IFLNK { throw SafePathError.symbolicLink }
            guard fileType == S_IFDIR, dirInfo.st_dev == homeInfo.st_dev else {
                throw SafePathError.outsideAllowedRoots
            }
        }
        return (cursor.resolvingSymlinksInPath().standardizedFileURL, homeInfo.st_dev)
    }

    private func verifyStrictDescendantNoSymlinks(
        _ target: URL,
        underCanonicalRoot canonicalRoot: URL,
        expectedDevice: dev_t,
        allowedTypes: Set<mode_t>
    ) throws -> URL {
        let standardizedTarget = target.standardizedFileURL
        var targetInfo = stat()
        guard standardizedTarget.path.withCString({ Darwin.lstat($0, &targetInfo) }) == 0 else {
            throw SafePathError.missing
        }
        let targetType = targetInfo.st_mode & S_IFMT
        if targetType == S_IFLNK { throw SafePathError.symbolicLink }
        guard allowedTypes.contains(targetType), targetInfo.st_dev == expectedDevice else {
            throw SafePathError.outsideAllowedRoots
        }

        // First walk lexical path segments relative to canonicalRoot (normalizing only
        // macOS /var, /tmp, /etc top-level aliases) so an intermediate symlink inside
        // canonicalRoot pointing to another directory within the same root is rejected.
        let lexicalTargetPath = Self.normalizedRealPOSIXPath(standardizedTarget)
        let lexicalRootPath = Self.normalizedRealPOSIXPath(canonicalRoot)
        let lexicalPrefix = lexicalRootPath + "/"
        if lexicalTargetPath.hasPrefix(lexicalPrefix), lexicalTargetPath != lexicalRootPath {
            let lexicalRelative = String(lexicalTargetPath.dropFirst(lexicalPrefix.count))
            var lexicalCursor = URL(fileURLWithPath: lexicalRootPath, isDirectory: true)
            for component in lexicalRelative.split(separator: "/") {
                lexicalCursor.appendPathComponent(String(component), isDirectory: false)
                var info = stat()
                guard lexicalCursor.path.withCString({ Darwin.lstat($0, &info) }) == 0 else {
                    throw SafePathError.missing
                }
                if (info.st_mode & S_IFMT) == S_IFLNK {
                    throw SafePathError.symbolicLink
                }
                guard info.st_dev == expectedDevice else {
                    throw SafePathError.outsideAllowedRoots
                }
            }
        } else {
            let resolvedTargetPath = Self.normalizedRealPOSIXPath(standardizedTarget.resolvingSymlinksInPath())
            if resolvedTargetPath != lexicalTargetPath {
                throw SafePathError.symbolicLink
            }
        }

        let resolved = standardizedTarget.resolvingSymlinksInPath().standardizedFileURL
        let prefix = canonicalRoot.path + "/"
        guard resolved.path.hasPrefix(prefix), resolved.path != canonicalRoot.path else {
            throw SafePathError.outsideAllowedRoots
        }
        let relative = String(resolved.path.dropFirst(prefix.count))
        var cursor = canonicalRoot
        for component in relative.split(separator: "/") {
            cursor.appendPathComponent(String(component), isDirectory: false)
            var info = stat()
            guard cursor.path.withCString({ Darwin.lstat($0, &info) }) == 0 else {
                throw SafePathError.missing
            }
            if (info.st_mode & S_IFMT) == S_IFLNK {
                throw SafePathError.symbolicLink
            }
            guard info.st_dev == expectedDevice else {
                throw SafePathError.outsideAllowedRoots
            }
        }
        return resolved
    }

    private func verifyExistingParentChainUnderRoot(
        resolvedParent: URL,
        canonicalRoot: URL,
        expectedDevice: dev_t
    ) -> Bool {
        if resolvedParent.path == canonicalRoot.path {
            return true
        }
        let prefix = canonicalRoot.path + "/"
        guard resolvedParent.path.hasPrefix(prefix) else { return false }
        let relative = String(resolvedParent.path.dropFirst(prefix.count))
        var cursor = canonicalRoot
        for component in relative.split(separator: "/") {
            cursor.appendPathComponent(String(component), isDirectory: true)
            var info = stat()
            guard cursor.path.withCString({ Darwin.lstat($0, &info) }) == 0,
                  (info.st_mode & S_IFMT) == S_IFDIR,
                  info.st_dev == expectedDevice else {
                return false
            }
        }
        return true
    }

    private func resolvedPackageStoreOrphanTarget(_ target: URL) throws -> URL {
        let allowedChains: [[String]] = [
            [".cache", "uv"],
            ["Library", "pnpm", "store"],
            ["Library", "Caches", "Homebrew", "downloads"]
        ]
        var lastError: Error = SafePathError.outsideAllowedRoots
        for components in allowedChains {
            do {
                let (root, dev) = try homeDeviceAndChain(components: components)
                return try verifyStrictDescendantNoSymlinks(
                    target,
                    underCanonicalRoot: root,
                    expectedDevice: dev,
                    allowedTypes: [S_IFREG, S_IFDIR]
                )
            } catch let err as SafePathError where err == .symbolicLink {
                throw err
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func isValidPackageStoreRestoreDestination(
        _ source: URL,
        resolvedParent: URL,
        trashType: mode_t
    ) -> Bool {
        guard trashType == S_IFREG || trashType == S_IFDIR else { return false }
        let allowedChains: [[String]] = [
            [".cache", "uv"],
            ["Library", "pnpm", "store"],
            ["Library", "Caches", "Homebrew", "downloads"]
        ]
        for components in allowedChains {
            guard let (root, dev) = try? homeDeviceAndChain(components: components) else { continue }
            if verifyExistingParentChainUnderRoot(resolvedParent: resolvedParent, canonicalRoot: root, expectedDevice: dev),
               !source.lastPathComponent.isEmpty,
               source.lastPathComponent != ".",
               source.lastPathComponent != ".." {
                return true
            }
        }
        return false
    }

    private func resolvedCodeSignCloneTarget(
        _ target: URL,
        customDarwinUserRoot: URL?
    ) throws -> URL {
        guard let darwinRoot = (customDarwinUserRoot ?? HiddenSpaceTrapScanner.currentDarwinUserRootDirectory())?.standardizedFileURL else {
            throw SafePathError.outsideAllowedRoots
        }
        let uid = Darwin.getuid()
        var darwinInfo = stat()
        guard darwinRoot.path.withCString({ Darwin.lstat($0, &darwinInfo) }) == 0,
              (darwinInfo.st_mode & S_IFMT) == S_IFDIR,
              darwinInfo.st_uid == uid else {
            throw SafePathError.outsideAllowedRoots
        }
        let xURL = darwinRoot.appendingPathComponent("X", isDirectory: true).standardizedFileURL
        var xInfo = stat()
        guard xURL.path.withCString({ Darwin.lstat($0, &xInfo) }) == 0 else {
            throw SafePathError.missing
        }
        if (xInfo.st_mode & S_IFMT) == S_IFLNK { throw SafePathError.symbolicLink }
        guard (xInfo.st_mode & S_IFMT) == S_IFDIR,
              xInfo.st_uid == uid,
              xInfo.st_dev == darwinInfo.st_dev else {
            throw SafePathError.outsideAllowedRoots
        }
        let canonicalX = xURL.resolvingSymlinksInPath().standardizedFileURL

        let parent = target.deletingLastPathComponent().standardizedFileURL
        let parentName = parent.lastPathComponent
        let targetName = target.lastPathComponent
        let suffix = ".code_sign_clone"
        guard parentName.hasSuffix(suffix),
              parentName.count > suffix.count,
              targetName.hasPrefix("code_sign_clone."),
              targetName.count > "code_sign_clone.".count else {
            throw SafePathError.outsideAllowedRoots
        }

        var parentInfo = stat()
        guard parent.path.withCString({ Darwin.lstat($0, &parentInfo) }) == 0 else {
            throw SafePathError.missing
        }
        if (parentInfo.st_mode & S_IFMT) == S_IFLNK { throw SafePathError.symbolicLink }
        guard (parentInfo.st_mode & S_IFMT) == S_IFDIR,
              parentInfo.st_uid == uid,
              parentInfo.st_dev == xInfo.st_dev else {
            throw SafePathError.outsideAllowedRoots
        }

        var targetInfo = stat()
        guard target.path.withCString({ Darwin.lstat($0, &targetInfo) }) == 0 else {
            throw SafePathError.missing
        }
        if (targetInfo.st_mode & S_IFMT) == S_IFLNK { throw SafePathError.symbolicLink }
        guard (targetInfo.st_mode & S_IFMT) == S_IFDIR,
              targetInfo.st_uid == uid,
              targetInfo.st_dev == xInfo.st_dev else {
            throw SafePathError.outsideAllowedRoots
        }

        let resolved = target.resolvingSymlinksInPath().standardizedFileURL
        let resolvedParent = resolved.deletingLastPathComponent()
        guard resolvedParent.deletingLastPathComponent() == canonicalX,
              resolvedParent.lastPathComponent == parentName,
              resolved.lastPathComponent == targetName else {
            throw SafePathError.outsideAllowedRoots
        }
        return resolved
    }

    private func isValidCodeSignCloneRestoreDestination(
        _ source: URL,
        customDarwinUserRoot: URL?
    ) -> Bool {
        guard let darwinRoot = (customDarwinUserRoot ?? HiddenSpaceTrapScanner.currentDarwinUserRootDirectory())?.standardizedFileURL else {
            return false
        }
        let uid = Darwin.getuid()
        var darwinInfo = stat()
        guard darwinRoot.path.withCString({ Darwin.lstat($0, &darwinInfo) }) == 0,
              (darwinInfo.st_mode & S_IFMT) == S_IFDIR,
              darwinInfo.st_uid == uid else {
            return false
        }
        let xURL = darwinRoot.appendingPathComponent("X", isDirectory: true).standardizedFileURL
        var xInfo = stat()
        guard xURL.path.withCString({ Darwin.lstat($0, &xInfo) }) == 0,
              (xInfo.st_mode & S_IFMT) == S_IFDIR,
              xInfo.st_uid == uid,
              xInfo.st_dev == darwinInfo.st_dev else {
            return false
        }
        let canonicalX = xURL.resolvingSymlinksInPath().standardizedFileURL

        let parent = source.deletingLastPathComponent().standardizedFileURL
        let parentName = parent.lastPathComponent
        let targetName = source.lastPathComponent
        let suffix = ".code_sign_clone"
        guard parentName.hasSuffix(suffix),
              parentName.count > suffix.count,
              targetName.hasPrefix("code_sign_clone."),
              targetName.count > "code_sign_clone.".count else {
            return false
        }
        var parentInfo = stat()
        guard parent.path.withCString({ Darwin.lstat($0, &parentInfo) }) == 0,
              (parentInfo.st_mode & S_IFMT) == S_IFDIR,
              parentInfo.st_uid == uid,
              parentInfo.st_dev == xInfo.st_dev else {
            return false
        }
        let resolvedParent = parent.resolvingSymlinksInPath().standardizedFileURL
        return resolvedParent.deletingLastPathComponent() == canonicalX
            && resolvedParent.lastPathComponent == parentName
    }

    private static func isValidHexKVDirectoryName(_ name: String) -> Bool {
        (8...128).contains(name.count) && name.allSatisfy(\.isHexDigit)
    }

    private func resolvedDeadMLXKVCacheTarget(_ target: URL) throws -> URL {
        let name = target.lastPathComponent
        guard Self.isValidHexKVDirectoryName(name) else {
            throw SafePathError.outsideAllowedRoots
        }
        let (kvRoot, dev) = try homeDeviceAndChain(components: [".mlx-serve", "kv-cache"])
        let resolved = try verifyStrictDescendantNoSymlinks(
            target,
            underCanonicalRoot: kvRoot,
            expectedDevice: dev,
            allowedTypes: [S_IFDIR]
        )
        guard resolved.deletingLastPathComponent() == kvRoot,
              resolved.lastPathComponent == name else {
            throw SafePathError.outsideAllowedRoots
        }
        return resolved
    }

    private func isValidDeadMLXKVCacheRestoreDestination(
        _ source: URL,
        resolvedParent: URL
    ) -> Bool {
        guard Self.isValidHexKVDirectoryName(source.lastPathComponent),
              let (kvRoot, _) = try? homeDeviceAndChain(components: [".mlx-serve", "kv-cache"]) else {
            return false
        }
        return resolvedParent == kvRoot
    }

    private static func isValidHuggingFaceBlobFileName(_ name: String) -> Bool {
        let base: String
        if name.hasSuffix(".incomplete") {
            base = String(name.dropLast(".incomplete".count))
        } else {
            base = name
        }
        return (base.count == 64 || base.count == 40) && base.allSatisfy(\.isHexDigit)
    }

    private func resolvedOrphanModelBlobTarget(_ target: URL, now: Date) throws -> URL {
        if LocalModelStorageInspector.isStrictOllamaPartialBlobFileName(target.lastPathComponent) {
            return try resolvedOllamaPartialBlobTarget(target, now: now)
        }
        let fileName = target.lastPathComponent
        guard Self.isValidHuggingFaceBlobFileName(fileName) else {
            throw SafePathError.outsideAllowedRoots
        }
        let (hubRoot, dev) = try homeDeviceAndChain(components: [".cache", "huggingface", "hub"])
        let blobsDir = target.deletingLastPathComponent().standardizedFileURL
        let repoDir = blobsDir.deletingLastPathComponent().standardizedFileURL
        guard blobsDir.lastPathComponent == "blobs",
              repoDir.lastPathComponent.hasPrefix("models--") else {
            throw SafePathError.outsideAllowedRoots
        }
        let resolved = try verifyStrictDescendantNoSymlinks(
            target,
            underCanonicalRoot: hubRoot,
            expectedDevice: dev,
            allowedTypes: [S_IFREG]
        )
        let resolvedBlobs = resolved.deletingLastPathComponent()
        let resolvedRepo = resolvedBlobs.deletingLastPathComponent()
        guard resolvedBlobs.lastPathComponent == "blobs",
              resolvedRepo.lastPathComponent.hasPrefix("models--"),
              resolvedRepo.deletingLastPathComponent() == hubRoot else {
            throw SafePathError.outsideAllowedRoots
        }
        var info = stat()
        guard resolved.path.withCString({ Darwin.lstat($0, &info) }) == 0,
              (info.st_mode & S_IFMT) == S_IFREG,
              info.st_nlink == 1 else {
            throw SafePathError.protectedPath
        }
        return resolved
    }

    private func isValidHuggingFaceOrphanBlobRestoreDestination(
        _ source: URL,
        resolvedParent: URL
    ) -> Bool {
        guard Self.isValidHuggingFaceBlobFileName(source.lastPathComponent),
              resolvedParent.lastPathComponent == "blobs",
              let (hubRoot, dev) = try? homeDeviceAndChain(components: [".cache", "huggingface", "hub"]) else {
            return false
        }
        let resolvedRepo = resolvedParent.deletingLastPathComponent()
        guard resolvedRepo.lastPathComponent.hasPrefix("models--"),
              resolvedRepo.deletingLastPathComponent() == hubRoot else {
            return false
        }
        return verifyExistingParentChainUnderRoot(
            resolvedParent: resolvedParent,
            canonicalRoot: hubRoot,
            expectedDevice: dev
        )
    }

    private static let modelRootComponentChains: [[String]] = [
        [".cache", "huggingface", "hub"],
        [".lmstudio", "models"],
        [".mlx-serve", "models"],
        ["mlx-models"],
        ["Models", "MLX"],
        [".mlx", "models"],
        [".omlx", "models"],
        [".cache", "mlx"],
        [".cache", "modelscope", "hub"]
    ]

    private func resolvedDormantModelWeightTarget(_ target: URL) throws -> URL {
        var lastError: Error = SafePathError.outsideAllowedRoots
        for chain in Self.modelRootComponentChains {
            do {
                let (root, dev) = try homeDeviceAndChain(components: chain)
                let isHFHub = chain == [".cache", "huggingface", "hub"]
                let allowedTypes: Set<mode_t> = isHFHub ? [S_IFDIR] : [S_IFDIR, S_IFREG]
                let resolved = try verifyStrictDescendantNoSymlinks(
                    target,
                    underCanonicalRoot: root,
                    expectedDevice: dev,
                    allowedTypes: allowedTypes
                )
                if isHFHub {
                    guard resolved.deletingLastPathComponent() == root,
                          resolved.lastPathComponent.hasPrefix("models--") else {
                        throw SafePathError.outsideAllowedRoots
                    }
                } else if resolved.pathExtension.lowercased() != "gguf" {
                    var info = stat()
                    guard resolved.path.withCString({ Darwin.lstat($0, &info) }) == 0,
                          (info.st_mode & S_IFMT) == S_IFDIR else {
                        throw SafePathError.outsideAllowedRoots
                    }
                }
                return resolved
            } catch let err as SafePathError where err == .symbolicLink {
                throw err
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func isValidDormantModelWeightRestoreDestination(
        _ source: URL,
        resolvedParent: URL,
        trashType: mode_t
    ) -> Bool {
        for chain in Self.modelRootComponentChains {
            guard let (root, dev) = try? homeDeviceAndChain(components: chain) else { continue }
            let isHFHub = chain == [".cache", "huggingface", "hub"]
            if isHFHub {
                if trashType == S_IFDIR,
                   resolvedParent == root,
                   source.lastPathComponent.hasPrefix("models--") {
                    return true
                }
            } else if verifyExistingParentChainUnderRoot(resolvedParent: resolvedParent, canonicalRoot: root, expectedDevice: dev) {
                if trashType == S_IFDIR || source.pathExtension.lowercased() == "gguf" {
                    return true
                }
            }
        }
        return false
    }

    private static let coldAgentSessionRootChains: [[String]] = [
        [".codex", "sessions"],
        ["Library", "Application Support", "orca", "agy-sessions"],
        ["Library", "Application Support", "orca", "chat-scratch"]
    ]

    private func resolvedColdAgentSessionTarget(_ target: URL) throws -> URL {
        let lowerName = target.lastPathComponent.lowercased()
        guard lowerName != ".env", !lowerName.hasPrefix(".env."),
              lowerName != "auth.json", lowerName != "credentials.json" else {
            throw SafePathError.protectedPath
        }
        var lastError: Error = SafePathError.outsideAllowedRoots
        for chain in Self.coldAgentSessionRootChains {
            do {
                let (root, dev) = try homeDeviceAndChain(components: chain)
                return try verifyStrictDescendantNoSymlinks(
                    target,
                    underCanonicalRoot: root,
                    expectedDevice: dev,
                    allowedTypes: [S_IFDIR, S_IFREG]
                )
            } catch let err as SafePathError where err == .symbolicLink {
                throw err
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func isValidColdAgentSessionRestoreDestination(
        _ source: URL,
        resolvedParent: URL
    ) -> Bool {
        let lowerName = source.lastPathComponent.lowercased()
        guard lowerName != ".env", !lowerName.hasPrefix(".env."),
              lowerName != "auth.json", lowerName != "credentials.json" else {
            return false
        }
        for chain in Self.coldAgentSessionRootChains {
            guard let (root, dev) = try? homeDeviceAndChain(components: chain) else { continue }
            if verifyExistingParentChainUnderRoot(resolvedParent: resolvedParent, canonicalRoot: root, expectedDevice: dev) {
                return true
            }
        }
        return false
    }

    private func resolvedOrphanedAppSupportTarget(_ target: URL) throws -> URL {
        let (appSupportRoot, dev) = try homeDeviceAndChain(components: ["Library", "Application Support"])
        let folderName = target.lastPathComponent
        let lowered = folderName.lowercased()
        guard !lowered.isEmpty,
              !lowered.hasPrefix("com.apple."),
              !lowered.hasPrefix("group.com.apple."),
              lowered != "cleannest",
              !HiddenSpaceTrapScanner.skippedAppSupportFolderNames.contains(lowered) else {
            throw SafePathError.protectedPath
        }
        let resolved = try verifyStrictDescendantNoSymlinks(
            target,
            underCanonicalRoot: appSupportRoot,
            expectedDevice: dev,
            allowedTypes: [S_IFDIR]
        )
        guard resolved.deletingLastPathComponent() == appSupportRoot else {
            throw SafePathError.outsideAllowedRoots
        }
        var info = stat()
        guard resolved.path.withCString({ Darwin.lstat($0, &info) }) == 0,
              info.st_uid == Darwin.getuid() else {
            throw SafePathError.outsideAllowedRoots
        }
        return resolved
    }

    private func allowedStaleWorktreeRoots() -> [URL] {
        let defaultWorktreeRoots = [
            ["orca", "workspaces"],
            [".orca", "workspace"],
            [".codex", "worktrees"],
            [".cursor", "worktrees"]
        ].compactMap { chain -> URL? in
            (try? homeDeviceAndChain(components: chain))?.root
        }
        let optedInCanonical = optedInWorkspaceRoots.compactMap { root -> URL? in
            guard Self.isAllowedWorkspaceRoot(root, homeDirectory: homeDirectory) else { return nil }
            return root.resolvingSymlinksInPath().standardizedFileURL
        }
        var unique: [URL] = []
        var seen = Set<String>()
        for root in optedInCanonical + defaultWorktreeRoots {
            if seen.insert(root.path).inserted {
                unique.append(root)
            }
        }
        return unique
    }

    private static func verifyManifestOnDisk(in projectRoot: URL, candidates: [String]) -> Bool {
        let direct = FileTree.directChildren(of: projectRoot, includingHidden: true)
        var regularFiles = Set<String>()
        for child in direct {
            var info = stat()
            if child.path.withCString({ Darwin.lstat($0, &info) }) == 0,
               (info.st_mode & S_IFMT) == S_IFREG {
                regularFiles.insert(child.lastPathComponent)
            }
        }
        return candidates.contains { regularFiles.contains($0) }
    }

    private static func hasAnchoredManifestUpToWorktreeRoot(
        artifactName: String,
        parentDir: URL,
        worktreeRoot: URL
    ) -> Bool {
        if AgentWorktreeSlimmer.hasAnchoredManifest(
            forArtifactDirectoryName: artifactName,
            startingAt: parentDir,
            boundedBy: worktreeRoot
        ) {
            return true
        }
        if let rule = ProjectArtifactManifestRule.rule(forArtifactDirectoryName: artifactName) {
            let canonicalBound = worktreeRoot.resolvingSymlinksInPath().standardizedFileURL
            var cursor = parentDir.resolvingSymlinksInPath().standardizedFileURL
            guard cursor.path == canonicalBound.path || cursor.path.hasPrefix(canonicalBound.path + "/") else {
                return false
            }
            while true {
                if rule.matchingManifestOnDisk(in: cursor) != nil {
                    return true
                }
                if cursor.path == canonicalBound.path || cursor.path == "/" { break }
                let next = cursor.deletingLastPathComponent().standardizedFileURL
                if next.path == cursor.path { break }
                cursor = next
            }
        }
        return false
    }

    private static func hasAnchoredManifestCandidates(
        candidates: [String],
        startingAt projectRoot: URL,
        boundedBy worktreeRoot: URL
    ) -> Bool {
        let canonicalBound = worktreeRoot.resolvingSymlinksInPath().standardizedFileURL
        var cursor = projectRoot.resolvingSymlinksInPath().standardizedFileURL
        guard cursor.path == canonicalBound.path || cursor.path.hasPrefix(canonicalBound.path + "/") else {
            return false
        }
        while true {
            if verifyManifestOnDisk(in: cursor, candidates: candidates) {
                return true
            }
            if cursor.path == canonicalBound.path || cursor.path == "/" { break }
            let next = cursor.deletingLastPathComponent().standardizedFileURL
            if next.path == cursor.path { break }
            cursor = next
        }
        return false
    }

    private func resolvedStaleWorktreeArtifactTarget(_ target: URL) throws -> URL {
        let standardized = target.standardizedFileURL
        let name = standardized.lastPathComponent
        if name == ".git" || standardized.pathComponents.contains(".git") {
            throw SafePathError.protectedPath
        }
        var targetInfo = stat()
        guard standardized.path.withCString({ Darwin.lstat($0, &targetInfo) }) == 0 else {
            throw SafePathError.missing
        }
        let targetType = targetInfo.st_mode & S_IFMT
        if targetType == S_IFLNK { throw SafePathError.symbolicLink }
        guard targetType == S_IFDIR else {
            throw SafePathError.outsideAllowedRoots
        }

        let roots = allowedStaleWorktreeRoots()
        guard !roots.isEmpty else {
            throw SafePathError.outsideAllowedRoots
        }
        let resolved = standardized.resolvingSymlinksInPath().standardizedFileURL
        guard let matchedRoot = roots.first(where: { resolved.path.hasPrefix($0.path + "/") }) else {
            throw SafePathError.outsideAllowedRoots
        }
        var rootInfo = stat()
        guard matchedRoot.path.withCString({ Darwin.lstat($0, &rootInfo) }) == 0,
              (rootInfo.st_mode & S_IFMT) == S_IFDIR else {
            throw SafePathError.outsideAllowedRoots
        }
        _ = try verifyStrictDescendantNoSymlinks(
            standardized,
            underCanonicalRoot: matchedRoot,
            expectedDevice: rootInfo.st_dev,
            allowedTypes: [S_IFDIR]
        )

        // Require the target to sit strictly inside an actual Git worktree/repository root
        // (never allowing the repository root itself or `.git` to be trashed).
        let parentDir = resolved.deletingLastPathComponent().standardizedFileURL
        let gitInfo = ProjectArtifactScanner.locateGitRepository(for: parentDir, boundedBy: matchedRoot)
        guard let repoRoot = gitInfo.repoRoot?.resolvingSymlinksInPath().standardizedFileURL,
              resolved.path != repoRoot.path,
              resolved.path.hasPrefix(repoRoot.path + "/") else {
            throw SafePathError.outsideAllowedRoots
        }

        // Check shared worktree manifest rules (`.build`, `target`, `node_modules`, `.turbo`,
        // `.next`, `.pytest_cache`, `out`, `venv`, `.venv`, etc.) walking up to `repoRoot`.
        if Self.hasAnchoredManifestUpToWorktreeRoot(
            artifactName: name,
            parentDir: parentDir,
            worktreeRoot: repoRoot
        ) {
            return resolved
        }

        // Check nested cache suffixes (`.turbo/cache`, `.next/cache`, `node_modules/.vite`, etc.)
        for entry in Self.allowedStaleWorktreeNestedCacheSuffixes where resolved.path.hasSuffix(entry.suffix) {
            let projectPath = String(resolved.path.dropLast(entry.suffix.count))
            let projectRoot = URL(fileURLWithPath: projectPath, isDirectory: true).standardizedFileURL
            if Self.hasAnchoredManifestCandidates(
                candidates: entry.manifests,
                startingAt: projectRoot,
                boundedBy: repoRoot
            ) {
                return resolved
            }
        }

        throw SafePathError.outsideAllowedRoots
    }

    private func isValidStaleWorktreeArtifactRestoreDestination(
        _ source: URL,
        resolvedParent: URL
    ) -> Bool {
        let name = source.lastPathComponent
        guard name != ".git", !source.pathComponents.contains(".git") else { return false }
        let roots = allowedStaleWorktreeRoots()
        guard let matchedRoot = roots.first(where: {
            resolvedParent.path == $0.path || resolvedParent.path.hasPrefix($0.path + "/")
        }) else {
            return false
        }
        var rootInfo = stat()
        guard matchedRoot.path.withCString({ Darwin.lstat($0, &rootInfo) }) == 0,
              (rootInfo.st_mode & S_IFMT) == S_IFDIR,
              verifyExistingParentChainUnderRoot(
                resolvedParent: resolvedParent,
                canonicalRoot: matchedRoot,
                expectedDevice: rootInfo.st_dev
              ) else {
            return false
        }

        let gitInfo = ProjectArtifactScanner.locateGitRepository(for: resolvedParent, boundedBy: matchedRoot)
        guard let repoRoot = gitInfo.repoRoot?.resolvingSymlinksInPath().standardizedFileURL else {
            return false
        }
        let reconstructedURL = resolvedParent.appendingPathComponent(name, isDirectory: true).standardizedFileURL
        guard reconstructedURL.path != repoRoot.path,
              reconstructedURL.path.hasPrefix(repoRoot.path + "/") else {
            return false
        }

        if Self.hasAnchoredManifestUpToWorktreeRoot(
            artifactName: name,
            parentDir: resolvedParent,
            worktreeRoot: repoRoot
        ) {
            return true
        }

        let reconstructedPath = reconstructedURL.path
        for entry in Self.allowedStaleWorktreeNestedCacheSuffixes where reconstructedPath.hasSuffix(entry.suffix) {
            let projectPath = String(reconstructedPath.dropLast(entry.suffix.count))
            let projectRoot = URL(fileURLWithPath: projectPath, isDirectory: true).standardizedFileURL
            if Self.hasAnchoredManifestCandidates(
                candidates: entry.manifests,
                startingAt: projectRoot,
                boundedBy: repoRoot
            ) {
                return true
            }
        }
        return false
    }

    private func resolvedContainerVirtualDiskTarget(_ target: URL) throws -> URL {
        var lastError: Error = SafePathError.outsideAllowedRoots
        for engine in ContainerEngineKind.allCases {
            do {
                let (root, dev) = try homeDeviceAndChain(components: engine.storageRootComponents)
                let resolved = try verifyStrictDescendantNoSymlinks(
                    target,
                    underCanonicalRoot: root,
                    expectedDevice: dev,
                    allowedTypes: [S_IFREG]
                )
                let prefix = root.path + "/"
                guard resolved.path.hasPrefix(prefix) else {
                    throw SafePathError.outsideAllowedRoots
                }
                let relativeComponents = String(resolved.path.dropFirst(prefix.count))
                    .split(separator: "/")
                    .map(String.init)
                guard engine.isValidVirtualDiskRelativeComponents(relativeComponents) else {
                    throw SafePathError.outsideAllowedRoots
                }
                return resolved
            } catch let err as SafePathError where err == .symbolicLink {
                throw err
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func isValidContainerVirtualDiskRestoreDestination(
        _ source: URL,
        resolvedParent: URL
    ) -> Bool {
        let leaf = source.lastPathComponent
        guard !leaf.isEmpty, leaf != ".", leaf != ".." else { return false }
        for engine in ContainerEngineKind.allCases {
            guard let (root, dev) = try? homeDeviceAndChain(components: engine.storageRootComponents) else {
                continue
            }
            guard verifyExistingParentChainUnderRoot(
                resolvedParent: resolvedParent,
                canonicalRoot: root,
                expectedDevice: dev
            ) else {
                continue
            }
            var relativeComponents: [String] = []
            if resolvedParent.path != root.path {
                let prefix = root.path + "/"
                guard resolvedParent.path.hasPrefix(prefix) else { continue }
                relativeComponents = String(resolvedParent.path.dropFirst(prefix.count))
                    .split(separator: "/")
                    .map(String.init)
            }
            relativeComponents.append(leaf)
            if engine.isValidVirtualDiskRelativeComponents(relativeComponents) {
                return true
            }
        }
        return false
    }

    /// Surgical, fail-closed validation for a single inactive Ollama `-partial*`
    /// download blob inside `~/.ollama/models/blobs`. Refuses symlinks, non-files,
    /// completed blobs, cross-volume directories, and blobs modified within 24h.
    public func resolvedOllamaPartialBlobTarget(
        _ target: URL,
        now: Date = Date()
    ) throws -> URL {
        let standardized = target.standardizedFileURL
        guard LocalModelStorageInspector.isStrictOllamaPartialBlobFileName(standardized.lastPathComponent) else {
            throw SafePathError.outsideAllowedRoots
        }

        var homeInfo = stat()
        guard homeDirectory.path.withCString({ lstat($0, &homeInfo) }) == 0,
              (homeInfo.st_mode & S_IFMT) == S_IFDIR else {
            throw SafePathError.outsideAllowedRoots
        }

        var cursor = homeDirectory
        for component in [".ollama", "models", "blobs"] {
            cursor.appendPathComponent(component, isDirectory: true)
            var dirInfo = stat()
            guard cursor.path.withCString({ lstat($0, &dirInfo) }) == 0 else {
                throw SafePathError.missing
            }
            let dirType = dirInfo.st_mode & S_IFMT
            if dirType == S_IFLNK { throw SafePathError.symbolicLink }
            guard dirType == S_IFDIR, dirInfo.st_dev == homeInfo.st_dev else {
                throw SafePathError.outsideAllowedRoots
            }
        }

        var fileInfo = stat()
        guard standardized.path.withCString({ lstat($0, &fileInfo) }) == 0 else {
            throw SafePathError.missing
        }
        let fileType = fileInfo.st_mode & S_IFMT
        if fileType == S_IFLNK { throw SafePathError.symbolicLink }
        guard fileType == S_IFREG, fileInfo.st_dev == homeInfo.st_dev else {
            throw SafePathError.outsideAllowedRoots
        }

        let canonicalBlobsRoot = cursor.resolvingSymlinksInPath().standardizedFileURL
        let resolved = standardized.resolvingSymlinksInPath().standardizedFileURL
        guard resolved.deletingLastPathComponent() == canonicalBlobsRoot,
              resolved.lastPathComponent == standardized.lastPathComponent else {
            throw SafePathError.outsideAllowedRoots
        }

        let modifiedAt = Date(
            timeIntervalSince1970: TimeInterval(fileInfo.st_mtimespec.tv_sec)
                + TimeInterval(fileInfo.st_mtimespec.tv_nsec) / 1_000_000_000
        )
        guard now.timeIntervalSince(modifiedAt) >= LocalModelStorageInspector.partialBlobMinimumInactiveSeconds else {
            throw SafePathError.protectedPath
        }
        return resolved
    }

    /// Surgical, fail-closed validation for a single broken user-domain LaunchAgent
    /// `.plist` directly inside `~/Library/LaunchAgents`.
    /// Refuses `/Library/LaunchAgents`, subdirectories, symlinks, non-regular files,
    /// non-`.plist` names, cross-volume directories, and oversized files.
    /// Normalizes only macOS's fixed Apple system root symlinks
    /// (`/var` -> `/private/var`, `/tmp` -> `/private/tmp`, `/etc` -> `/private/etc`)
    /// into a canonical POSIX path string without calling `resolvingSymlinksInPath()`
    /// on any user-controlled component (and without `standardizedFileURL` stripping `/private`).
    public static func normalizedRealPOSIXPath(_ url: URL) -> String {
        let path = url.standardizedFileURL.path
        for prefix in ["/var", "/tmp", "/etc"] {
            if path == prefix || path.hasPrefix(prefix + "/") {
                return "/private" + path
            }
        }
        return path
    }

    /// Walks every path component from `/` down to `directory` with `lstat`
    /// (never following symlinks) and returns true only when every component is a real `S_IFDIR`.
    public static func isRealDirectoryChainWithoutSymlinks(_ directory: URL) -> Bool {
        let normalizedPath = normalizedRealPOSIXPath(directory)
        guard normalizedPath.hasPrefix("/") else { return false }
        let segments = normalizedPath.split(separator: "/", omittingEmptySubsequences: true)
        guard !segments.isEmpty else { return false }

        var cursor = ""
        for segment in segments {
            let component = String(segment)
            guard !component.isEmpty, component != ".", component != ".." else { return false }
            cursor += "/" + component
            var info = stat()
            guard cursor.withCString({ Darwin.lstat($0, &info) }) == 0,
                  (info.st_mode & S_IFMT) == S_IFDIR else {
                return false
            }
        }
        return true
    }

    public func allowedBrokenSymlinkDirectories() -> [URL] {
        [
            homeDirectory.appendingPathComponent(".local/bin", isDirectory: true).standardizedFileURL,
            URL(fileURLWithPath: "/opt/homebrew/bin", isDirectory: true).standardizedFileURL
        ]
    }

    /// Returns true only when `directory` is an explicit allowlisted user-writable
    /// CLI bin directory whose entire parent chain from `/` contains no symlinks (`lstat`),
    /// owned by and writable by current UID.
    public func isUserWritableBrokenSymlinkDirectory(
        _ directory: URL,
        allowedDirectories: [URL]? = nil
    ) -> Bool {
        let normalizedPath = Self.normalizedRealPOSIXPath(directory)
        let allowedPaths = (allowedDirectories ?? allowedBrokenSymlinkDirectories())
            .map(Self.normalizedRealPOSIXPath)
        guard allowedPaths.contains(normalizedPath) else { return false }
        guard Self.isRealDirectoryChainWithoutSymlinks(directory) else { return false }

        var dirInfo = stat()
        guard normalizedPath.withCString({ Darwin.lstat($0, &dirInfo) }) == 0,
              (dirInfo.st_mode & S_IFMT) == S_IFDIR,
              dirInfo.st_uid == UInt32(Darwin.getuid()),
              normalizedPath.withCString({ Darwin.access($0, W_OK | X_OK) }) == 0 else {
            return false
        }

        // For `~/.local/bin`, also enforce same-volume invariant against `homeDirectory`.
        let normalizedHomePath = Self.normalizedRealPOSIXPath(homeDirectory)
        let localBinPath = normalizedHomePath + "/.local/bin"
        if normalizedPath == localBinPath {
            var homeInfo = stat()
            guard normalizedHomePath.withCString({ Darwin.lstat($0, &homeInfo) }) == 0,
                  (homeInfo.st_mode & S_IFMT) == S_IFDIR,
                  dirInfo.st_dev == homeInfo.st_dev else {
                return false
            }
        }
        return true
    }

    /// Fail-closed preflight for moving a single broken symlink to Trash:
    /// - Parent directory must be an allowlisted user-writable non-symlink directory
    /// - Target itself MUST be a symbolic link (`lstat` -> `S_IFLNK`, never following the link)
    /// - Target's destination MUST still be broken (`stat` fails with `ENOENT`/`ENOTDIR`/`ELOOP`)
    public func resolvedBrokenSymlinkTarget(
        _ target: URL,
        allowedDirectories: [URL]? = nil
    ) throws -> URL {
        let standardized = target.standardizedFileURL
        let fileName = standardized.lastPathComponent
        guard !fileName.isEmpty,
              !fileName.contains("/"),
              fileName != ".",
              fileName != ".." else {
            throw SafePathError.outsideAllowedRoots
        }

        let parent = standardized.deletingLastPathComponent().standardizedFileURL
        guard isUserWritableBrokenSymlinkDirectory(parent, allowedDirectories: allowedDirectories) else {
            throw SafePathError.protectedPath
        }

        var linkInfo = stat()
        guard standardized.path.withCString({ lstat($0, &linkInfo) }) == 0 else {
            throw SafePathError.missing
        }
        guard (linkInfo.st_mode & S_IFMT) == S_IFLNK else {
            throw CleanupEvidenceError.targetChanged
        }

        var targetInfo = stat()
        guard standardized.path.withCString({ stat($0, &targetInfo) }) != 0 else {
            // Symlink now resolves to an existing target — refuse to trash.
            throw CleanupEvidenceError.targetChanged
        }
        let err = errno
        guard err == ENOENT || err == ENOTDIR || err == ELOOP else {
            throw SafePathError.protectedPath
        }

        return standardized
    }

    public func resolvedOrphanedUserLaunchAgentPlistTarget(_ target: URL) throws -> URL {
        let standardized = target.standardizedFileURL
        let fileName = standardized.lastPathComponent
        guard standardized.pathExtension.lowercased() == "plist",
              !fileName.isEmpty,
              fileName != ".plist",
              !fileName.contains("/"),
              fileName != ".",
              fileName != ".." else {
            throw SafePathError.outsideAllowedRoots
        }

        var homeInfo = stat()
        guard homeDirectory.path.withCString({ lstat($0, &homeInfo) }) == 0,
              (homeInfo.st_mode & S_IFMT) == S_IFDIR else {
            throw SafePathError.outsideAllowedRoots
        }

        var cursor = homeDirectory
        for component in ["Library", "LaunchAgents"] {
            cursor.appendPathComponent(component, isDirectory: true)
            var dirInfo = stat()
            guard cursor.path.withCString({ lstat($0, &dirInfo) }) == 0 else {
                throw SafePathError.missing
            }
            let dirType = dirInfo.st_mode & S_IFMT
            if dirType == S_IFLNK { throw SafePathError.symbolicLink }
            guard dirType == S_IFDIR, dirInfo.st_dev == homeInfo.st_dev else {
                throw SafePathError.outsideAllowedRoots
            }
        }

        var fileInfo = stat()
        guard standardized.path.withCString({ lstat($0, &fileInfo) }) == 0 else {
            throw SafePathError.missing
        }
        let fileType = fileInfo.st_mode & S_IFMT
        if fileType == S_IFLNK { throw SafePathError.symbolicLink }
        guard fileType == S_IFREG,
              fileInfo.st_dev == homeInfo.st_dev,
              fileInfo.st_size > 0,
              Int64(fileInfo.st_size) <= MacDevDoctorScanner.maximumLaunchAgentPlistBytes else {
            throw SafePathError.outsideAllowedRoots
        }

        let canonicalLaunchAgentsRoot = cursor.resolvingSymlinksInPath().standardizedFileURL
        let resolved = standardized.resolvingSymlinksInPath().standardizedFileURL
        guard resolved.deletingLastPathComponent() == canonicalLaunchAgentsRoot,
              resolved.lastPathComponent == fileName else {
            throw SafePathError.outsideAllowedRoots
        }
        return resolved
    }

    public func validateApplicationTarget(_ target: URL) throws {
        guard FileManager.default.fileExists(atPath: target.path) else { throw SafePathError.missing }
        if (try? target.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
            throw SafePathError.symbolicLink
        }

        let resolved = target.resolvingSymlinksInPath().standardizedFileURL
        let applicationRoots = [
            systemApplicationsDirectory,
            homeDirectory.appendingPathComponent("Applications", isDirectory: true)
        ].map { $0.resolvingSymlinksInPath().standardizedFileURL }

        let isStandardApp = resolved.pathExtension.lowercased() == "app"
        let isBackupBundle = Self.isOrphanedApplicationBackupBundle(resolved)
        guard isStandardApp || isBackupBundle,
              applicationRoots.contains(where: { resolved.deletingLastPathComponent().path == $0.path }) else {
            throw SafePathError.invalidApplication
        }
        guard !protectedApplicationPaths.contains(resolved.path) else {
            throw SafePathError.currentApplication
        }
        _ = try ApplicationFileIdentity.capture(at: resolved)
    }

    public static func isOrphanedApplicationBackupBundle(
        _ url: URL,
        fileManager: FileManager = .default
    ) -> Bool {
        let name = url.lastPathComponent.lowercased()
        guard url.pathExtension.lowercased() != "app",
              name.contains(".app.backup") || name.contains(".app.old") || name.contains(".app.bak") else {
            return false
        }
        var isDir: ObjCBool = false
        let plistPath = url.appendingPathComponent("Contents/Info.plist").path
        return fileManager.fileExists(atPath: url.path, isDirectory: &isDir)
            && isDir.boolValue
            && fileManager.fileExists(atPath: plistPath)
    }

    public func applicationIdentity(for target: URL) throws -> ApplicationFileIdentity {
        try validateApplicationTarget(target)
        return try ApplicationFileIdentity.capture(at: target.resolvingSymlinksInPath().standardizedFileURL)
    }
}

public struct TrashService: Sendable {
    public typealias ApplicationRecycler = @Sendable (ApplicationTrashRequest) async throws -> URL?
    public typealias ApplicationMovePermissionProbe = @Sendable (URL, URL) -> Bool
    public typealias CleanupActivityProbe = @Sendable () async -> AgentWorkspaceOpenFileProbe.Result
    typealias DependencyRecycler = @Sendable (URL) throws -> URL?
    typealias CleanupRecycler = @Sendable (URL) throws -> URL?

    private let policy: SafePathPolicy
    private let applicationRecycler: ApplicationRecycler
    private let applicationMovePermissionProbe: ApplicationMovePermissionProbe
    private let dependencyRecycler: DependencyRecycler
    private let cleanupActivityProbe: CleanupActivityProbe
    private let cleanupRecycler: CleanupRecycler

    public init(
        policy: SafePathPolicy = SafePathPolicy(),
        applicationRecycler: @escaping ApplicationRecycler,
        cleanupActivityProbe: @escaping CleanupActivityProbe = { await AgentWorkspaceOpenFileProbe().capture() }
    ) {
        self.policy = policy
        self.applicationRecycler = applicationRecycler
        self.applicationMovePermissionProbe = {
            ApplicationMovePermissionProbeSystem.canMoveWithoutAuthorization(
                source: $0,
                trashDirectory: $1
            )
        }
        self.dependencyRecycler = Self.recycleDependencyThroughFileManager
        self.cleanupActivityProbe = cleanupActivityProbe
        self.cleanupRecycler = Self.recycleCleanupThroughFileManager
    }

    public init(
        policy: SafePathPolicy,
        applicationRecycler: @escaping ApplicationRecycler,
        applicationMovePermissionProbe: @escaping ApplicationMovePermissionProbe,
        cleanupActivityProbe: @escaping CleanupActivityProbe = { await AgentWorkspaceOpenFileProbe().capture() }
    ) {
        self.policy = policy
        self.applicationRecycler = applicationRecycler
        self.applicationMovePermissionProbe = applicationMovePermissionProbe
        self.dependencyRecycler = Self.recycleDependencyThroughFileManager
        self.cleanupActivityProbe = cleanupActivityProbe
        self.cleanupRecycler = Self.recycleCleanupThroughFileManager
    }

    init(
        policy: SafePathPolicy,
        applicationRecycler: @escaping ApplicationRecycler,
        dependencyRecycler: @escaping DependencyRecycler,
        cleanupActivityProbe: @escaping CleanupActivityProbe = { await AgentWorkspaceOpenFileProbe().capture() },
        cleanupRecycler: @escaping CleanupRecycler = Self.recycleCleanupThroughFileManager
    ) {
        self.policy = policy
        self.applicationRecycler = applicationRecycler
        self.applicationMovePermissionProbe = {
            ApplicationMovePermissionProbeSystem.canMoveWithoutAuthorization(
                source: $0,
                trashDirectory: $1
            )
        }
        self.dependencyRecycler = dependencyRecycler
        self.cleanupActivityProbe = cleanupActivityProbe
        self.cleanupRecycler = cleanupRecycler
    }

    public func applicationRemovalRequirement(
        for target: URL,
        expectedIdentity: ApplicationFileIdentity? = nil,
        expectedBundleIdentifier: String? = nil,
        currentUserID: UInt32 = geteuid()
    ) throws -> ApplicationRemovalRequirement {
        let identity = try policy.applicationIdentity(for: target)
        if let expectedIdentity, identity != expectedIdentity {
            throw SafePathError.applicationChanged
        }
        if let expectedBundleIdentifier,
           !expectedBundleIdentifier.isEmpty,
           Bundle(url: target)?.bundleIdentifier != expectedBundleIdentifier {
            throw SafePathError.applicationChanged
        }
        let parent = target.resolvingSymlinksInPath().standardizedFileURL.deletingLastPathComponent().path
        let systemApplicationsPath = policy.systemApplicationsDirectory
            .resolvingSymlinksInPath()
            .standardizedFileURL
            .path
        let trashDirectory = policy.homeDirectory.appendingPathComponent(".Trash", isDirectory: true)
        if parent == systemApplicationsPath,
           identity.ownerUserID != currentUserID,
           !applicationMovePermissionProbe(target, trashDirectory) {
            return .administratorAuthentication
        }
        return .standard
    }

    /// Moves a single inactive (>=24h) Ollama orphan `-partial*` blob to Trash
    /// after verifying path safety, `CleanupFileIdentity`, and `lsof` inactivity.
    public func trashOllamaPartialBlob(
        _ blob: LocalModelOrphanBlob,
        now: Date = Date()
    ) async -> TrashOutcome {
        guard let rawPath = blob.filePath else {
            return Self.cleanupFailureOutcome(
                source: policy.homeDirectory.appendingPathComponent(".ollama/models/blobs/\(blob.fileName)"),
                error: SafePathError.outsideAllowedRoots
            )
        }
        let source = URL(fileURLWithPath: rawPath, isDirectory: false).standardizedFileURL
        guard blob.isPartialDownload,
              let expectedIdentity = blob.fileIdentity else {
            return Self.cleanupFailureOutcome(source: source, error: CleanupEvidenceError.targetChanged)
        }

        let policy = self.policy
        let activityProbe = self.cleanupActivityProbe
        let recycler = self.cleanupRecycler
        return await Task.detached(priority: .userInitiated) {
            do {
                let validated = try policy.resolvedOllamaPartialBlobTarget(source, now: now)
                guard try CleanupFileIdentity.capture(at: validated) == expectedIdentity else {
                    throw CleanupEvidenceError.targetChanged
                }
                let snapshot = await activityProbe()
                try CleanupActivityPreflight.validate(target: validated, snapshot: snapshot)

                // Re-verify immediately before moving to Trash to narrow TOCTOU.
                let finalValidated = try policy.resolvedOllamaPartialBlobTarget(source, now: now)
                guard finalValidated == validated,
                      try CleanupFileIdentity.capture(at: finalValidated) == expectedIdentity else {
                    throw CleanupEvidenceError.targetChanged
                }
                let identityBefore = try CleanupExecutionIdentity.capture(at: finalValidated)
                let resultingURL = try recycler(finalValidated)
                guard let destination = resultingURL?.standardizedFileURL,
                      !FileManager.default.fileExists(atPath: source.path),
                      FileManager.default.fileExists(atPath: destination.path),
                      destination.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
                        == policy.homeDirectory.appendingPathComponent(".Trash", isDirectory: true)
                            .resolvingSymlinksInPath().standardizedFileURL,
                      try CleanupExecutionIdentity.capture(at: destination) == identityBefore else {
                    throw WorkspaceRecycleError.missingResult
                }
                return TrashOutcome(
                    source: source,
                    trashedURL: destination,
                    errorDescription: nil
                )
            } catch {
                return Self.cleanupFailureOutcome(source: source, error: error)
            }
        }.value
    }

    /// Moves a single verified broken symbolic link inside an allowlisted user-writable
    /// directory (`~/.local/bin` or user-owned `/opt/homebrew/bin`) to Trash without
    /// following the symlink, re-verifying `lstat` (`S_IFLNK`), broken target (`stat`),
    /// and `CleanupExecutionIdentity` immediately before recycling.
    public func trashBrokenSymlink(
        _ finding: BrokenSymlinkFinding,
        allowedDirectories: [URL]? = nil
    ) async -> TrashOutcome {
        let source = URL(fileURLWithPath: finding.symlinkPath, isDirectory: false).standardizedFileURL
        guard finding.canSafelyMoveToTrash,
              let expectedIdentity = finding.symlinkIdentity else {
            return Self.cleanupFailureOutcome(source: source, error: SafePathError.protectedPath)
        }

        let policy = self.policy
        let recycler = self.cleanupRecycler
        return await Task.detached(priority: .userInitiated) {
            do {
                let validated = try policy.resolvedBrokenSymlinkTarget(
                    source,
                    allowedDirectories: allowedDirectories
                )
                let identityBefore = try CleanupExecutionIdentity.captureSymbolicLink(at: validated)
                guard identityBefore == expectedIdentity else {
                    throw CleanupEvidenceError.targetChanged
                }

                let resultingURL = try recycler(validated)
                var sourceCheck = stat()
                var destCheck = stat()
                guard let destination = resultingURL?.standardizedFileURL,
                      source.path.withCString({ lstat($0, &sourceCheck) }) != 0,
                      destination.path.withCString({ lstat($0, &destCheck) }) == 0,
                      (destCheck.st_mode & S_IFMT) == S_IFLNK,
                      destination.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
                        == policy.homeDirectory.appendingPathComponent(".Trash", isDirectory: true)
                            .resolvingSymlinksInPath().standardizedFileURL,
                      try CleanupExecutionIdentity.captureSymbolicLink(at: destination) == identityBefore else {
                    throw WorkspaceRecycleError.missingResult
                }
                return TrashOutcome(
                    source: source,
                    trashedURL: destination,
                    errorDescription: nil
                )
            } catch {
                return Self.cleanupFailureOutcome(source: source, error: error)
            }
        }.value
    }

    /// Moves a single verified `.orphanedBrokenPlist` user LaunchAgent plist inside
    /// `~/Library/LaunchAgents` to Trash after re-verifying path safety,
    /// `CleanupFileIdentity`, live `.orphanedBrokenPlist` status, and open-file inactivity.
    /// `/Library/LaunchAgents` (system agents) and healthy/invalid plists are always refused.
    public func trashOrphanedUserLaunchAgent(
        _ entry: LaunchAgentAuditEntry
    ) async -> TrashOutcome {
        let source = URL(fileURLWithPath: entry.plistPath, isDirectory: false).standardizedFileURL
        guard entry.scope == .userAgent,
              entry.status == .orphanedBrokenPlist,
              entry.canSafelyMoveToTrash else {
            return Self.cleanupFailureOutcome(source: source, error: SafePathError.protectedPath)
        }
        guard let expectedIdentity = entry.fileIdentity else {
            return Self.cleanupFailureOutcome(source: source, error: CleanupEvidenceError.targetChanged)
        }

        let policy = self.policy
        let activityProbe = self.cleanupActivityProbe
        let recycler = self.cleanupRecycler
        return await Task.detached(priority: .userInitiated) {
            do {
                let validated = try policy.resolvedOrphanedUserLaunchAgentPlistTarget(source)
                guard try CleanupFileIdentity.capture(at: validated) == expectedIdentity else {
                    throw CleanupEvidenceError.targetChanged
                }
                guard let rechecked = MacDevDoctorScanner.inspectLaunchAgentPlist(
                    at: validated,
                    scope: .userAgent,
                    homeDirectory: policy.homeDirectory,
                    inspectCodeSigning: false
                ),
                      rechecked.status == .orphanedBrokenPlist,
                      rechecked.canSafelyMoveToTrash else {
                    throw CleanupEvidenceError.targetChanged
                }

                let snapshot = await activityProbe()
                try CleanupActivityPreflight.validate(target: validated, snapshot: snapshot)

                let finalValidated = try policy.resolvedOrphanedUserLaunchAgentPlistTarget(source)
                guard finalValidated == validated,
                      try CleanupFileIdentity.capture(at: finalValidated) == expectedIdentity else {
                    throw CleanupEvidenceError.targetChanged
                }

                let identityBefore = try CleanupExecutionIdentity.capture(at: finalValidated)
                let resultingURL = try recycler(finalValidated)
                guard let destination = resultingURL?.standardizedFileURL,
                      !FileManager.default.fileExists(atPath: source.path),
                      FileManager.default.fileExists(atPath: destination.path),
                      destination.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
                        == policy.homeDirectory.appendingPathComponent(".Trash", isDirectory: true)
                            .resolvingSymlinksInPath().standardizedFileURL,
                      try CleanupExecutionIdentity.capture(at: destination) == identityBefore else {
                    throw WorkspaceRecycleError.missingResult
                }
                return TrashOutcome(
                    source: source,
                    trashedURL: destination,
                    errorDescription: nil
                )
            } catch {
                return Self.cleanupFailureOutcome(source: source, error: error)
            }
        }.value
    }

    /// Domain-routed fail-closed trash execution for Pro Autopilot targets.
    /// Validates per-domain path boundaries without widening `cleanupRoots`, runs
    /// live `lsof` activity preflight, verifies `(st_dev, st_ino)` across move, and
    /// routes to real system Trash by default (or a verified `home/.Trash` directory
    /// when isolated test storage is explicitly supplied).
    public func trashProAutopilotTarget(
        _ target: URL,
        domain: ProAutopilotDomain,
        customDarwinUserRoot: URL? = nil,
        isolatedTrashDirectory: URL? = nil,
        now: Date = Date()
    ) async -> TrashOutcome {
        let source = target.standardizedFileURL
        let policy = self.policy
        let activityProbe = self.cleanupActivityProbe
        let recycler: CleanupRecycler = { validated in
            if let isolatedTrashDirectory {
                return try Self.recycleIntoVerifiedIsolatedTrash(
                    validated,
                    trashDirectory: isolatedTrashDirectory,
                    expectedHome: policy.homeDirectory
                )
            }
            return try Self.recycleCleanupThroughFileManager(validated)
        }
        let expectedTrashParent = (isolatedTrashDirectory ?? policy.homeDirectory.appendingPathComponent(".Trash", isDirectory: true))
            .resolvingSymlinksInPath()
            .standardizedFileURL

        return await Task.detached(priority: .userInitiated) {
            do {
                let validated = try policy.resolvedProAutopilotTarget(
                    source,
                    domain: domain,
                    customDarwinUserRoot: customDarwinUserRoot,
                    now: now
                )
                let snapshot = await activityProbe()
                try CleanupActivityPreflight.validate(target: validated, snapshot: snapshot)

                // Revalidate immediately before mutation to narrow TOCTOU window.
                let finalValidated = try policy.resolvedProAutopilotTarget(
                    source,
                    domain: domain,
                    customDarwinUserRoot: customDarwinUserRoot,
                    now: now
                )
                guard finalValidated == validated else {
                    throw CleanupEvidenceError.targetChanged
                }
                let identityBefore = try CleanupExecutionIdentity.capture(at: finalValidated, allowSymbolicLink: false)
                let resultingURL = try recycler(finalValidated)
                var sourceCheck = stat()
                guard let destination = resultingURL?.standardizedFileURL,
                      finalValidated.path.withCString({ Darwin.lstat($0, &sourceCheck) }) != 0,
                      FileManager.default.fileExists(atPath: destination.path),
                      destination.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL == expectedTrashParent,
                      try CleanupExecutionIdentity.capture(at: destination, allowSymbolicLink: false) == identityBefore else {
                    throw WorkspaceRecycleError.missingResult
                }
                return TrashOutcome(
                    source: source,
                    trashedURL: destination,
                    errorDescription: nil
                )
            } catch {
                return Self.cleanupFailureOutcome(source: source, error: error)
            }
        }.value
    }

    private static func recycleIntoVerifiedIsolatedTrash(
        _ source: URL,
        trashDirectory: URL,
        expectedHome: URL
    ) throws -> URL {
        let expectedTrash = expectedHome.appendingPathComponent(".Trash", isDirectory: true).standardizedFileURL
        let stdTrash = trashDirectory.standardizedFileURL
        guard stdTrash == expectedTrash else {
            throw SafePathError.outsideAllowedRoots
        }
        var trashInfo = stat()
        guard stdTrash.path.withCString({ Darwin.lstat($0, &trashInfo) }) == 0,
              (trashInfo.st_mode & S_IFMT) == S_IFDIR,
              trashInfo.st_uid == Darwin.getuid() else {
            throw SafePathError.protectedPath
        }
        var sourceInfo = stat()
        guard source.path.withCString({ Darwin.lstat($0, &sourceInfo) }) == 0,
              (sourceInfo.st_mode & S_IFMT) != S_IFLNK,
              sourceInfo.st_dev == trashInfo.st_dev else {
            throw SafePathError.outsideAllowedRoots
        }
        let baseName = source.lastPathComponent
        var candidate = stdTrash.appendingPathComponent(baseName, isDirectory: false)
        var probe = stat()
        if candidate.path.withCString({ Darwin.lstat($0, &probe) }) == 0 {
            let suffix = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8)
            candidate = stdTrash.appendingPathComponent("\(baseName)-\(suffix)", isDirectory: false)
        }
        try FileManager.default.moveItem(at: source, to: candidate)
        return candidate
    }

    public func trashCleanupTargets(_ targets: [URL]) async -> [TrashOutcome] {
        await trash(
            targets,
            activityProbe: cleanupActivityProbe,
            recycler: cleanupRecycler,
            allowWorkspaceArtifact: { _ in false }
        ) { target in
            try policy.resolvedCleanupTarget(target)
        }
    }

    public func trashCleanupCandidates(_ candidates: [CleanupCandidate]) async -> [TrashOutcome] {
        let candidatesByPath = Dictionary(
            candidates.map {
                ($0.url.standardizedFileURL.path, $0)
            },
            uniquingKeysWith: { first, _ in first }
        )
        return await trash(
            candidates.map(\.url),
            activityProbe: cleanupActivityProbe,
            recycler: cleanupRecycler,
            allowWorkspaceArtifact: { target in
                candidatesByPath[target.standardizedFileURL.path]?.kind.isWorkspaceProjectArtifact == true
            }
        ) { target in
            guard let candidate = candidatesByPath[target.standardizedFileURL.path] else {
                throw CleanupEvidenceError.targetChanged
            }
            try policy.validateCleanupCandidate(candidate)
            try CleanupEvidenceValidator.validate(candidate)
            return try policy.resolvedCleanupCandidateTarget(candidate)
        }
    }

    /// Moves only dependency nodes that were proven App-owned and explicitly
    /// approved for post-App removal. Every path is revalidated against its
    /// scan-time filesystem identity immediately before mutation.
    public func trashApplicationDependencies(
        _ nodes: [ApplicationDependencyNode]
    ) async -> [TrashOutcome] {
        let policy = self.policy
        let dependencyRecycler = self.dependencyRecycler
        return await Task.detached(priority: .userInitiated) {
            nodes.map { node in
                let source = node.url.standardizedFileURL
                do {
                    guard node.ownership == .applicationOwned,
                          node.action == .removeAfterApplication,
                          let expectedIdentity = node.identity else {
                        throw SafePathError.protectedPath
                    }
                    let validated = try policy.resolvedCleanupTarget(source)
                    guard try ApplicationDependencyIdentity.capture(at: validated) == expectedIdentity else {
                        throw SafePathError.applicationChanged
                    }
                    try policy.revalidateBeforeMutation(validated)
                    let resultingURL = try dependencyRecycler(validated)
                    guard !FileManager.default.fileExists(atPath: source.path),
                          let destination = resultingURL,
                          FileManager.default.fileExists(atPath: destination.path) else {
                        throw WorkspaceRecycleError.missingResult
                    }
                    return TrashOutcome(
                        source: source,
                        trashedURL: destination,
                        errorDescription: nil
                    )
                } catch {
                    let nsError = error as NSError
                    let kind: TrashFailureKind
                    if error as? SafePathError == .applicationChanged {
                        kind = .targetChanged
                    } else if error is SafePathError {
                        kind = .validation
                    } else {
                        kind = .operationFailed
                    }
                    return TrashOutcome(
                        source: source,
                        trashedURL: nil,
                        errorDescription: error.localizedDescription,
                        failureKind: kind,
                        technicalDescription: CoreText.format("错误域：%@\n错误码：%@\n目标：%@\n系统说明：%@", "\(nsError.domain)", "\(nsError.code)", "\(source.path)", "\(nsError.localizedDescription)")
                    )
                }
            }
        }.value
    }

    private static let recycleDependencyThroughFileManager: DependencyRecycler = { source in
        var resultingURL: NSURL?
        try FileManager.default.trashItem(at: source, resultingItemURL: &resultingURL)
        return resultingURL as URL?
    }

    private static let recycleCleanupThroughFileManager: CleanupRecycler = { source in
        #if DEBUG
        if ProcessInfo.processInfo.environment["CLEANNEST_UI_TEST_SAFE_RECYCLER"] != nil {
            return try recycleCleanupIntoIsolatedHomeTrash(source)
        }
        #endif
        var resultingURL: NSURL?
        try FileManager.default.trashItem(at: source, resultingItemURL: &resultingURL)
        return resultingURL as URL?
    }

    #if DEBUG
    /// UI verification only: FileManager.trashItem ignores CFFIXED_USER_HOME
    /// when choosing the real account's Trash. An explicit, matching test root
    /// keeps debug fixture moves inside that fixture; release builds never
    /// compile this alternate mutation path.
    private static func recycleCleanupIntoIsolatedHomeTrash(_ source: URL) throws -> URL {
        let fileManager = FileManager.default
        let home = fileManager.homeDirectoryForCurrentUser.standardizedFileURL
        guard let configuredRoot = ProcessInfo.processInfo.environment["CLEANNEST_UI_TEST_SAFE_RECYCLER"],
              URL(fileURLWithPath: configuredRoot).standardizedFileURL == home,
              source.standardizedFileURL.path.hasPrefix(home.path + "/") else {
            throw NSError(
                domain: "CleanNest.UITestSafeRecycler",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "隔离测试回收器的 Home 或源路径不匹配，未移动文件。"]
            )
        }
        let trash = home.appendingPathComponent(".Trash", isDirectory: true)
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: trash.path, isDirectory: &isDirectory),
              isDirectory.boolValue,
              try trash.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw NSError(
                domain: "CleanNest.UITestSafeRecycler",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "隔离测试废纸篓不存在或不安全，未移动文件。"]
            )
        }
        let destination = trash.appendingPathComponent(source.lastPathComponent)
        guard !fileManager.fileExists(atPath: destination.path) else {
            throw NSError(
                domain: "CleanNest.UITestSafeRecycler",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "隔离测试废纸篓已有同名项目，未覆盖任何文件。"]
            )
        }
        try fileManager.moveItem(at: source, to: destination)
        return destination
    }
    #endif

    public func trashApplication(
        _ target: URL,
        expectedIdentity: ApplicationFileIdentity? = nil,
        expectedBundleIdentifier: String? = nil
    ) async -> TrashOutcome {
        let source = URL(fileURLWithPath: target.path, isDirectory: true).standardizedFileURL
        do {
            try policy.validateApplicationTarget(source)
            let firstIdentity = try policy.applicationIdentity(for: source)
            if let expectedIdentity, firstIdentity != expectedIdentity {
                throw SafePathError.applicationChanged
            }
            if let expectedBundleIdentifier, !expectedBundleIdentifier.isEmpty {
                guard Bundle(url: source)?.bundleIdentifier == expectedBundleIdentifier else {
                    throw SafePathError.applicationChanged
                }
            }

            // Keep an async boundary between the scan-time check and the final
            // execution-time check so path replacement is caught before Finder
            // receives the request.
            await Task.yield()
            try Task.checkCancellation()
            try policy.validateApplicationTarget(source)
            let finalIdentity = try policy.applicationIdentity(for: source)
            guard finalIdentity == firstIdentity else {
                throw SafePathError.applicationChanged
            }

            let trashDirectory = policy.homeDirectory.appendingPathComponent(".Trash", isDirectory: true)
            let request = ApplicationTrashRequest(
                source: source,
                expectedIdentity: finalIdentity,
                expectedBundleIdentifier: expectedBundleIdentifier,
                trashDirectory: trashDirectory
            )
            guard let trashedURL = try await applicationRecycler(request) else {
                throw WorkspaceRecycleError.missingResult
            }
            guard !FileManager.default.fileExists(atPath: source.path) else {
                throw WorkspaceRecycleError.sourceStillPresent
            }
            let destination = trashedURL.standardizedFileURL
            let destinationValues = try? destination.resourceValues(forKeys: [.isSymbolicLinkKey])
            let expectedTrashParent = trashDirectory.resolvingSymlinksInPath().standardizedFileURL
            let actualTrashParent = destination
                .resolvingSymlinksInPath()
                .standardizedFileURL
                .deletingLastPathComponent()
            guard FileManager.default.fileExists(atPath: destination.path),
                  destinationValues?.isSymbolicLink != true,
                  actualTrashParent == expectedTrashParent,
                  (try? ApplicationFileIdentity.capture(at: destination)) == finalIdentity else {
                throw WorkspaceRecycleError.missingResult
            }
            if let expectedBundleIdentifier,
               !expectedBundleIdentifier.isEmpty,
               Bundle(url: destination)?.bundleIdentifier != expectedBundleIdentifier {
                throw WorkspaceRecycleError.missingResult
            }
            return TrashOutcome(
                source: source,
                trashedURL: destination,
                errorDescription: nil
            )
        } catch {
            return applicationFailureOutcome(source: source, error: error)
        }
    }

    private func trash(
        _ targets: [URL],
        activityProbe: @escaping CleanupActivityProbe,
        recycler: @escaping CleanupRecycler,
        allowWorkspaceArtifact: @escaping @Sendable (URL) -> Bool,
        validator: @escaping @Sendable (URL) throws -> URL
    ) async -> [TrashOutcome] {
        let policy = self.policy
        return await Task.detached(priority: .userInitiated) {
            var outcomes: [Int: TrashOutcome] = [:]
            var prepared: [(index: Int, source: URL, validated: URL, isWorkspaceArtifact: Bool)] = []

            // Preserve the existing validation errors and their priority. Only
            // candidates that still have valid scan evidence need an lsof pass.
            for (index, source) in targets.enumerated() {
                do {
                    let validated = try validator(source)
                    prepared.append((index, source, validated, allowWorkspaceArtifact(source)))
                } catch {
                    outcomes[index] = Self.cleanupFailureOutcome(source: source, error: error)
                }
            }

            // Batch gate: one snapshot classifies every prepared item. An
            // unavailable table blocks all valid items; active evidence blocks
            // only its matching target and never misattributes sibling paths.
            if !prepared.isEmpty {
                let snapshot = await activityProbe()
                let activityIndex = CleanupActivityPreflight.Index(snapshot: snapshot)
                for item in prepared {
                    do {
                        try activityIndex.validate(target: item.validated)
                    } catch {
                        outcomes[item.index] = Self.cleanupFailureOutcome(source: item.source, error: error)
                    }
                }
            }

            for item in prepared where outcomes[item.index] == nil {
                do {
                    // Repeat identity/path validation and capture a fresh open-
                    // file table immediately before this item's real mutation.
                    let validated = try validator(item.source)
                    try policy.revalidateBeforeMutation(
                        validated,
                        allowWorkspaceArtifact: item.isWorkspaceArtifact
                    )
                    let identityBefore = try CleanupExecutionIdentity.capture(at: validated)
                    let snapshot = await activityProbe()
                    try CleanupActivityPreflight.validate(target: validated, snapshot: snapshot)
                    try policy.revalidateBeforeMutation(
                        validated,
                        allowWorkspaceArtifact: item.isWorkspaceArtifact
                    )
                    let resultingURL = try recycler(validated)
                    guard let destination = resultingURL?.standardizedFileURL,
                          !FileManager.default.fileExists(atPath: item.source.path),
                          FileManager.default.fileExists(atPath: destination.path),
                          destination.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
                            == policy.homeDirectory.appendingPathComponent(".Trash", isDirectory: true)
                                .resolvingSymlinksInPath().standardizedFileURL,
                          try CleanupExecutionIdentity.capture(at: destination) == identityBefore else {
                        throw WorkspaceRecycleError.missingResult
                    }
                    outcomes[item.index] = TrashOutcome(
                        source: item.source,
                        trashedURL: destination,
                        errorDescription: nil
                    )
                } catch {
                    outcomes[item.index] = Self.cleanupFailureOutcome(source: item.source, error: error)
                }
            }

            return targets.indices.map { index in
                outcomes[index] ?? Self.cleanupFailureOutcome(
                    source: targets[index],
                    error: WorkspaceRecycleError.missingResult
                )
            }
        }.value
    }

    private static func cleanupFailureOutcome(source: URL, error: Error) -> TrashOutcome {
        let nsError = error as NSError
        let failureKind: TrashFailureKind
        if error is CleanupEvidenceError {
            failureKind = .targetChanged
        } else if let activityError = error as? CleanupActivityError {
            switch activityError {
            case .activeFile:
                failureKind = .activeFile
            case .probeUnavailable:
                failureKind = .activityProbeUnavailable
            }
        } else if error is SafePathError {
            failureKind = .validation
        } else if Self.isPermissionFailure(nsError) {
            failureKind = .permissionDenied
        } else {
            failureKind = .operationFailed
        }
        let message = failureKind == .permissionDenied
            ? "macOS 未授予移动此项目所需的权限；该项目未移动。"
            : error.localizedDescription
        return TrashOutcome(
            source: source,
            trashedURL: nil,
            errorDescription: message,
            failureKind: failureKind,
            technicalDescription: CoreText.format("操作：通用清理执行前复核\n错误域：%@\n错误码：%@\n目标：%@\n系统说明：%@", "\(nsError.domain)", "\(nsError.code)", "\(source.path)", "\(nsError.localizedDescription)")
        )
    }

    private func applicationFailureOutcome(source: URL, error: Error) -> TrashOutcome {
        let nsError = error as NSError
        let failureKind: TrashFailureKind
        let message: String

        if !FileManager.default.fileExists(atPath: source.path) {
            failureKind = .missingResult
            message = "App 已离开原位置，但 CleanNest 无法确认它仍是废纸篓中的同一项目；相关文件未处理，请检查废纸篓。"
        } else if let safeError = error as? SafePathError {
            failureKind = safeError == .applicationChanged ? .targetChanged : .validation
            message = safeError.localizedDescription
        } else if Self.isAuthorizationCancellation(nsError) {
            failureKind = .authorizationCancelled
            message = "已取消 macOS 管理员认证；App 和相关文件均未改动。"
        } else if Self.isAuthorizationDenial(nsError) {
            failureKind = .authorizationDenied
            message = "macOS 管理员认证没有通过；App 和相关文件均未改动。"
        } else if Self.isAutomationDenial(nsError) {
            failureKind = .automationDenied
            message = "macOS 已阻止 CleanNest 控制 Finder；App 和相关文件均未改动。可在“隐私与安全性 → 自动化”中检查权限。"
        } else if Self.isPermissionFailure(nsError) {
            failureKind = .permissionDenied
            message = "macOS 未授予移动此 App 所需的权限；App 和相关文件均未改动。"
        } else if error as? WorkspaceRecycleError == .missingResult {
            failureKind = .missingResult
            message = "macOS 没有确认 App 已进入废纸篓；相关文件未处理。"
        } else if error as? WorkspaceRecycleError == .sourceStillPresent {
            failureKind = .missingResult
            message = "macOS 返回后 App 仍在原位置；相关文件未处理。"
        } else {
            failureKind = .operationFailed
            message = "macOS 未能将此 App 移到废纸篓；App 和相关文件均未改动。"
        }

        let technicalDescription = [
            "操作：通过 CleanNest 安全废纸篓通道移动 App",
            CoreText.format("目标：%@", "\(source.path)"),
            CoreText.format("错误域：%@", "\(nsError.domain)"),
            CoreText.format("错误码：%@", "\(nsError.code)"),
            CoreText.format("系统说明：%@", "\(nsError.localizedDescription)")
        ].joined(separator: "\n")

        return TrashOutcome(
            source: source,
            trashedURL: nil,
            errorDescription: message,
            failureKind: failureKind,
            technicalDescription: technicalDescription
        )
    }

    private static func isAuthorizationCancellation(_ error: NSError) -> Bool {
        (error.domain == NSCocoaErrorDomain && error.code == NSUserCancelledError)
            || (error.domain == NSOSStatusErrorDomain && error.code == Int(errAuthorizationCanceled))
            || (error.domain == NSOSStatusErrorDomain && error.code == -128)
    }

    private static func isPermissionFailure(_ error: NSError) -> Bool {
        if error.domain == NSCocoaErrorDomain {
            return error.code == NSFileWriteNoPermissionError
                || error.code == NSFileReadNoPermissionError
        }
        if error.domain == NSPOSIXErrorDomain {
            return error.code == Int(EACCES) || error.code == Int(EPERM)
        }
        return false
    }

    private static func isAuthorizationDenial(_ error: NSError) -> Bool {
        error.domain == NSOSStatusErrorDomain && error.code == Int(errAuthorizationDenied)
    }

    private static func isAutomationDenial(_ error: NSError) -> Bool {
        error.domain == NSOSStatusErrorDomain && error.code == -1743
    }
}

private enum WorkspaceRecycleError: LocalizedError, Equatable {
    case missingResult
    case sourceStillPresent

    var errorDescription: String? {
        switch self {
        case .missingResult:
            return "NSWorkspace 没有返回废纸篓目标。"
        case .sourceStillPresent:
            return "NSWorkspace 返回后源路径仍然存在。"
        }
    }
}

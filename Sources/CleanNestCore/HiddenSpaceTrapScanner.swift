import Darwin
import Foundation

public struct ActiveLockedCodeSignClone: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let path: String
    public let allocatedBytes: Int64
    public let processName: String?
    public let processID: Int32?
    public let openHandleCount: Int

    public var id: String { path }

    public init(
        path: String,
        allocatedBytes: Int64,
        processName: String? = nil,
        processID: Int32? = nil,
        openHandleCount: Int = 1
    ) {
        self.path = path
        self.allocatedBytes = max(0, allocatedBytes)
        self.processName = processName
        self.processID = processID
        self.openHandleCount = max(1, openHandleCount)
    }
}

public struct CodeSignCloneTrapGroup: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let bundleIdentifier: String
    public let appDisplayName: String
    public let containerPath: String
    public let totalCloneCount: Int
    public let staleClonePaths: [String]
    public let reclaimableBytes: Int64
    public let activeLockedClones: [ActiveLockedCodeSignClone]
    public let oldestModifiedAt: Date?
    public let latestModifiedAt: Date?

    public init(
        id: String,
        bundleIdentifier: String,
        appDisplayName: String,
        containerPath: String,
        totalCloneCount: Int,
        staleClonePaths: [String],
        reclaimableBytes: Int64,
        oldestModifiedAt: Date?,
        latestModifiedAt: Date?,
        activeLockedClones: [ActiveLockedCodeSignClone] = []
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.appDisplayName = appDisplayName
        self.containerPath = containerPath
        self.totalCloneCount = max(0, totalCloneCount)
        self.staleClonePaths = staleClonePaths
        self.reclaimableBytes = max(0, reclaimableBytes)
        self.activeLockedClones = activeLockedClones
        self.oldestModifiedAt = oldestModifiedAt
        self.latestModifiedAt = latestModifiedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, bundleIdentifier, appDisplayName, containerPath, totalCloneCount
        case staleClonePaths, reclaimableBytes, activeLockedClones, oldestModifiedAt, latestModifiedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(String.self, forKey: .id),
            bundleIdentifier: try c.decode(String.self, forKey: .bundleIdentifier),
            appDisplayName: try c.decode(String.self, forKey: .appDisplayName),
            containerPath: try c.decode(String.self, forKey: .containerPath),
            totalCloneCount: try c.decode(Int.self, forKey: .totalCloneCount),
            staleClonePaths: try c.decode([String].self, forKey: .staleClonePaths),
            reclaimableBytes: try c.decode(Int64.self, forKey: .reclaimableBytes),
            oldestModifiedAt: try c.decodeIfPresent(Date.self, forKey: .oldestModifiedAt),
            latestModifiedAt: try c.decodeIfPresent(Date.self, forKey: .latestModifiedAt),
            activeLockedClones: try c.decodeIfPresent([ActiveLockedCodeSignClone].self, forKey: .activeLockedClones) ?? []
        )
    }

    public var staleCloneCount: Int { staleClonePaths.count }
    public var activeLockedCloneCount: Int { activeLockedClones.count }
    public var activeLockedBytes: Int64 {
        activeLockedClones.reduce(0) { $0 + max(0, $1.allocatedBytes) }
    }
}

public enum ProjectBuildCacheKind: String, CaseIterable, Codable, Hashable, Sendable {
    case turborepoCache
    case nextjsCache
    case viteCache
    case nodeModulesCache
    case parcelCache
    case nuxtCache
    case angularCache
    case playwrightArtifacts

    public var displayName: String {
        switch self {
        case .turborepoCache: return "Turborepo 编译缓存 (.turbo/cache)"
        case .nextjsCache: return "Next.js 网页编译缓存 (.next/cache)"
        case .viteCache: return "Vite 前端预构建缓存 (node_modules/.vite)"
        case .nodeModulesCache: return "前端工具构建缓存 (node_modules/.cache)"
        case .parcelCache: return "Parcel 打包缓存 (.parcel-cache)"
        case .nuxtCache: return "Nuxt 编译缓存 (.nuxt/.cache)"
        case .angularCache: return "Angular 编译缓存 (.angular/cache)"
        case .playwrightArtifacts: return "浏览器自动化测试快照缓存 (Playwright)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .turborepoCache: return ".turbo/cache"
        case .nextjsCache: return ".next/cache"
        case .viteCache: return "node_modules/.vite"
        case .nodeModulesCache: return "node_modules/.cache"
        case .parcelCache: return ".parcel-cache"
        case .nuxtCache: return ".nuxt/.cache"
        case .angularCache: return ".angular/cache"
        case .playwrightArtifacts: return "Playwright 快照"
        }
    }
}

public struct ProjectBuildCacheTrapItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let projectName: String
    public let projectPath: String
    public let cachePath: String
    public let kind: ProjectBuildCacheKind
    public let allocatedBytes: Int64
    public let lastModifiedAt: Date?

    public init(
        id: String,
        projectName: String,
        projectPath: String,
        cachePath: String,
        kind: ProjectBuildCacheKind,
        allocatedBytes: Int64,
        lastModifiedAt: Date?
    ) {
        self.id = id
        self.projectName = projectName
        self.projectPath = projectPath
        self.cachePath = cachePath
        self.kind = kind
        self.allocatedBytes = max(0, allocatedBytes)
        self.lastModifiedAt = lastModifiedAt
    }
}

public struct OrphanedAppSupportTrapItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let folderName: String
    public let displayName: String
    public let directoryPath: String
    public let allocatedBytes: Int64
    public let lastModifiedAt: Date?
    public let isConfirmedUninstalled: Bool

    public init(
        id: String,
        folderName: String,
        displayName: String,
        directoryPath: String,
        allocatedBytes: Int64,
        lastModifiedAt: Date?,
        isConfirmedUninstalled: Bool
    ) {
        self.id = id
        self.folderName = folderName
        self.displayName = displayName
        self.directoryPath = directoryPath
        self.allocatedBytes = max(0, allocatedBytes)
        self.lastModifiedAt = lastModifiedAt
        self.isConfirmedUninstalled = isConfirmedUninstalled
    }
}

public struct TrashPendingSpaceEvidence: Codable, Equatable, Sendable {
    public let measuredTrashBytes: Int64?
    public let measuredItemCount: Int
    public let recentCleanNestMovedBytes: Int64
    public let trashIsTCCRestricted: Bool

    public init(
        measuredTrashBytes: Int64? = nil,
        measuredItemCount: Int = 0,
        recentCleanNestMovedBytes: Int64 = 0,
        trashIsTCCRestricted: Bool = false
    ) {
        self.measuredTrashBytes = measuredTrashBytes.map { max(0, $0) }
        self.measuredItemCount = max(0, measuredItemCount)
        self.recentCleanNestMovedBytes = max(0, recentCleanNestMovedBytes)
        self.trashIsTCCRestricted = trashIsTCCRestricted
    }

    public var effectivePendingBytes: Int64 {
        if let measuredTrashBytes {
            return measuredTrashBytes
        }
        return recentCleanNestMovedBytes
    }

    public var shouldHighlightReminder: Bool {
        effectivePendingBytes >= 1_000_000_000
    }
}

public struct HiddenSpaceTrapSnapshot: Codable, Equatable, Sendable {
    public let capturedAt: Date
    public let codeSignCloneGroups: [CodeSignCloneTrapGroup]
    public let projectBuildCaches: [ProjectBuildCacheTrapItem]
    public let orphanedAppSupportItems: [OrphanedAppSupportTrapItem]
    public let trashEvidence: TrashPendingSpaceEvidence

    public init(
        capturedAt: Date = Date(),
        codeSignCloneGroups: [CodeSignCloneTrapGroup] = [],
        projectBuildCaches: [ProjectBuildCacheTrapItem] = [],
        orphanedAppSupportItems: [OrphanedAppSupportTrapItem] = [],
        trashEvidence: TrashPendingSpaceEvidence = TrashPendingSpaceEvidence()
    ) {
        self.capturedAt = capturedAt
        self.codeSignCloneGroups = codeSignCloneGroups
        self.projectBuildCaches = projectBuildCaches
        self.orphanedAppSupportItems = orphanedAppSupportItems
        self.trashEvidence = trashEvidence
    }

    public static let empty = HiddenSpaceTrapSnapshot(capturedAt: .distantPast)

    public var totalCodeSignCloneBytes: Int64 {
        codeSignCloneGroups.reduce(0) { $0 + $1.reclaimableBytes }
    }

    public var totalStaleCloneCount: Int {
        codeSignCloneGroups.reduce(0) { $0 + $1.staleCloneCount }
    }

    public var totalProjectBuildCacheBytes: Int64 {
        projectBuildCaches.reduce(0) { $0 + $1.allocatedBytes }
    }

    public var totalOrphanedAppSupportBytes: Int64 {
        orphanedAppSupportItems.reduce(0) { $0 + $1.allocatedBytes }
    }
}

public struct HiddenSpaceTrapScanner: Sendable {
    public struct Configuration: Sendable {
        public var homeDirectory: URL
        public var customDarwinUserRoot: URL?
        public var customWorkspaceRoots: [URL]?
        public var installedApplicationDirectories: [URL]?
        public var hasFullDiskAccess: Bool
        public var recentCleanNestMovedBytes: Int64
        public var minimumCloneAgeSeconds: TimeInterval
        public var minimumCloneGroupBytes: Int64
        public var minimumProjectCacheIdleSeconds: TimeInterval
        public var minimumProjectCacheBytes: Int64
        public var minimumOrphanAppSupportBytes: Int64
        public var minimumHugeInstalledAppSupportBytes: Int64
        public var maximumProjectDirectoriesVisited: Int
        public var maximumProjectDepth: Int

        public init(
            homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
            customDarwinUserRoot: URL? = nil,
            customWorkspaceRoots: [URL]? = nil,
            installedApplicationDirectories: [URL]? = nil,
            hasFullDiskAccess: Bool = false,
            recentCleanNestMovedBytes: Int64 = 0,
            minimumCloneAgeSeconds: TimeInterval = 2 * 3_600,
            minimumCloneGroupBytes: Int64 = 200_000_000,
            minimumProjectCacheIdleSeconds: TimeInterval = 1_800,
            minimumProjectCacheBytes: Int64 = 100_000_000,
            minimumOrphanAppSupportBytes: Int64 = 1_000_000_000,
            minimumHugeInstalledAppSupportBytes: Int64 = 10_000_000_000,
            maximumProjectDirectoriesVisited: Int = 600,
            maximumProjectDepth: Int = 3
        ) {
            self.homeDirectory = homeDirectory.standardizedFileURL
            self.customDarwinUserRoot = customDarwinUserRoot?.standardizedFileURL
            self.customWorkspaceRoots = customWorkspaceRoots?.map(\.standardizedFileURL)
            self.installedApplicationDirectories = installedApplicationDirectories?.map(\.standardizedFileURL)
            self.hasFullDiskAccess = hasFullDiskAccess
            self.recentCleanNestMovedBytes = max(0, recentCleanNestMovedBytes)
            self.minimumCloneAgeSeconds = max(0, minimumCloneAgeSeconds)
            self.minimumCloneGroupBytes = max(0, minimumCloneGroupBytes)
            self.minimumProjectCacheIdleSeconds = max(0, minimumProjectCacheIdleSeconds)
            self.minimumProjectCacheBytes = max(0, minimumProjectCacheBytes)
            self.minimumOrphanAppSupportBytes = max(0, minimumOrphanAppSupportBytes)
            self.minimumHugeInstalledAppSupportBytes = max(0, minimumHugeInstalledAppSupportBytes)
            self.maximumProjectDirectoriesVisited = max(16, maximumProjectDirectoriesVisited)
            self.maximumProjectDepth = max(1, min(6, maximumProjectDepth))
        }
    }

    public let configuration: Configuration

    public init(configuration: Configuration = Configuration()) {
        self.configuration = configuration
    }

    public static func currentDarwinUserRootDirectory() -> URL? {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let written = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count)
        guard written > 0 else { return nil }
        let tempPath = String(cString: buffer)
        guard !tempPath.isEmpty else { return nil }
        let resolvedTemp = URL(fileURLWithPath: tempPath, isDirectory: true)
            .resolvingSymlinksInPath()
            .standardizedFileURL
        let userRoot = resolvedTemp.deletingLastPathComponent().standardizedFileURL
        guard userRoot.path.hasPrefix("/private/var/folders/") || userRoot.path.hasPrefix("/var/folders/") else {
            return nil
        }
        return userRoot
    }

    public func scan(
        runningBundleIdentifiers: Set<String>? = nil,
        openFilePaths: [String]? = nil,
        openFileRecords: [AgentWorkspaceOpenFile]? = nil,
        openFileProbeFailed: Bool = false,
        now: Date = Date()
    ) -> HiddenSpaceTrapSnapshot {
        let installedIndex = buildInstalledAppIndex()
        let activeBundles = runningBundleIdentifiers ?? Self.activeProcessBundleHints(installedIndex: installedIndex)

        let clones = scanCodeSignClones(
            installedIndex: installedIndex,
            activeBundles: activeBundles,
            openFilePaths: openFilePaths,
            openFileRecords: openFileRecords,
            openFileProbeFailed: openFileProbeFailed,
            now: now
        )
        let buildCaches = scanProjectBuildCaches(now: now)
        let appSupport = scanOrphanedAppSupport(
            installedIndex: installedIndex,
            activeBundles: activeBundles
        )
        let trash = inspectTrashEvidence()

        return HiddenSpaceTrapSnapshot(
            capturedAt: now,
            codeSignCloneGroups: clones,
            projectBuildCaches: buildCaches,
            orphanedAppSupportItems: appSupport,
            trashEvidence: trash
        )
    }

    // MARK: - 1. macOS /private/var/folders/.../X/*.code_sign_clone Bloat

    private func scanCodeSignClones(
        installedIndex: InstalledAppIndex,
        activeBundles: Set<String>,
        openFilePaths: [String]?,
        openFileRecords: [AgentWorkspaceOpenFile]?,
        openFileProbeFailed: Bool,
        now: Date
    ) -> [CodeSignCloneTrapGroup] {
        guard let userRoot = configuration.customDarwinUserRoot ?? Self.currentDarwinUserRootDirectory() else {
            return []
        }
        let xDir = userRoot.appendingPathComponent("X", isDirectory: true).standardizedFileURL
        let currentUID = getuid()
        guard let xStat = Self.lstatInfo(at: xDir.path),
              (xStat.st_mode & S_IFMT) == S_IFDIR,
              xStat.st_uid == currentUID else {
            return []
        }

        let children = (try? FileManager.default.contentsOfDirectory(
            at: xDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []

        var cachedOpenRecords: [AgentWorkspaceOpenFile]? = openFileRecords
        var attemptedSyncProbe = false
        var probeUnavailable = openFileProbeFailed
        let cachedOpenPaths: [String]? = openFilePaths

        func resolveOpenMatches(under clonePath: String) -> (count: Int, processName: String?, processID: Int32?, probeFailed: Bool) {
            if probeUnavailable {
                return (1, "lsof_probe_unavailable", nil, true)
            }
            if cachedOpenRecords == nil && cachedOpenPaths == nil && !attemptedSyncProbe {
                attemptedSyncProbe = true
                if let captured = Self.captureCurrentUserOpenFilesSync() {
                    cachedOpenRecords = captured
                } else {
                    probeUnavailable = true
                    return (1, "lsof_probe_unavailable", nil, true)
                }
            }
            let prefixes = ProPreferenceLedger.equivalentCanonicalPaths(clonePath)
            func matchesPath(_ raw: String) -> Bool {
                let norm = IdleStorageProbe.systemPath(CleanNestPath.fastNormalized(raw))
                return prefixes.contains { prefix in
                    norm == prefix || norm.hasPrefix(prefix + "/")
                }
            }
            if let records = cachedOpenRecords {
                let hits = records.filter { matchesPath($0.path) }
                if !hits.isEmpty {
                    let first = hits[0]
                    return (hits.count, first.commandName, first.processID, false)
                }
            }
            if let paths = cachedOpenPaths {
                let count = paths.reduce(0) { $0 + (matchesPath($1) ? 1 : 0) }
                if count > 0 {
                    return (count, nil, nil, false)
                }
            }
            return (0, nil, nil, false)
        }

        var groups: [CodeSignCloneTrapGroup] = []
        let suffix = ".code_sign_clone"

        for containerURL in children {
            let name = containerURL.lastPathComponent
            guard name.hasSuffix(suffix), name.count > suffix.count else { continue }
            let standardizedContainer = containerURL.standardizedFileURL
            guard let cStat = Self.lstatInfo(at: standardizedContainer.path),
                  (cStat.st_mode & S_IFMT) == S_IFDIR,
                  cStat.st_uid == currentUID,
                  cStat.st_dev == xStat.st_dev else {
                continue
            }

            let bundleID = String(name.dropLast(suffix.count))
            let cloneEntries = (try? FileManager.default.contentsOfDirectory(
                at: standardizedContainer,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )) ?? []

            struct CloneCandidate {
                let path: String
                let modifiedAt: Date
            }

            var validClones: [CloneCandidate] = []
            for cloneURL in cloneEntries {
                let cloneName = cloneURL.lastPathComponent
                guard cloneName.hasPrefix("code_sign_clone.") else { continue }
                let cleanClone = cloneURL.standardizedFileURL
                guard let info = Self.lstatInfo(at: cleanClone.path),
                      (info.st_mode & S_IFMT) == S_IFDIR,
                      info.st_uid == currentUID,
                      info.st_dev == xStat.st_dev else {
                    continue
                }
                let mod = Self.modificationDate(from: info)
                validClones.append(CloneCandidate(path: cleanClone.path, modifiedAt: mod))
            }

            guard !validClones.isEmpty else { continue }
            validClones.sort { $0.modifiedAt > $1.modifiedAt }

            let loweredBundle = bundleID.lowercased()
            let appIsActive = activeBundles.contains(loweredBundle)
            let newestAge = now.timeIntervalSince(validClones[0].modifiedAt)
            let keepNewestOne = appIsActive || newestAge < 12 * 3_600

            var stalePaths: [String] = []
            var reclaimable: Int64 = 0
            var activeLockedClones: [ActiveLockedCodeSignClone] = []
            var lockedTotalBytes: Int64 = 0
            for (idx, clone) in validClones.enumerated() {
                if idx == 0 && keepNewestOne {
                    continue
                }
                let age = now.timeIntervalSince(clone.modifiedAt)
                guard age >= configuration.minimumCloneAgeSeconds else {
                    continue
                }
                let metrics = Self.measureDirectoryAllocatedBytes(
                    at: clone.path,
                    expectedDevice: xStat.st_dev,
                    maximumEntries: 40_000
                )
                guard metrics.allocatedBytes > 0 else { continue }
                let openMatch = resolveOpenMatches(under: clone.path)
                if openMatch.probeFailed || openMatch.count > 0 {
                    activeLockedClones.append(
                        ActiveLockedCodeSignClone(
                            path: clone.path,
                            allocatedBytes: metrics.allocatedBytes,
                            processName: openMatch.processName,
                            processID: openMatch.processID,
                            openHandleCount: openMatch.count
                        )
                    )
                    lockedTotalBytes += metrics.allocatedBytes
                } else {
                    stalePaths.append(clone.path)
                    reclaimable += metrics.allocatedBytes
                }
            }

            let combinedBytes = reclaimable + lockedTotalBytes
            guard (!stalePaths.isEmpty || !activeLockedClones.isEmpty),
                  combinedBytes >= configuration.minimumCloneGroupBytes else {
                continue
            }

            let displayName = Self.friendlyBundleDisplayName(
                bundleID: bundleID,
                installedIndex: installedIndex
            )
            groups.append(
                CodeSignCloneTrapGroup(
                    id: standardizedContainer.path,
                    bundleIdentifier: bundleID,
                    appDisplayName: displayName,
                    containerPath: standardizedContainer.path,
                    totalCloneCount: validClones.count,
                    staleClonePaths: stalePaths,
                    reclaimableBytes: reclaimable,
                    oldestModifiedAt: validClones.last?.modifiedAt,
                    latestModifiedAt: validClones.first?.modifiedAt,
                    activeLockedClones: activeLockedClones
                )
            )
        }

        return groups.sorted { ($0.reclaimableBytes + $0.activeLockedBytes) > ($1.reclaimableBytes + $1.activeLockedBytes) }
    }

    private static func captureCurrentUserOpenFilesSync() -> [AgentWorkspaceOpenFile]? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        process.arguments = ["-nP", "-a", "-u", String(getuid()), "-Fpcn"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0,
                  let text = String(data: data, encoding: .utf8) else {
                return nil
            }
            let parsed = AgentWorkspaceOpenFileProbe.parseLsofFieldOutput(text)
            return parsed.isEmpty ? nil : parsed
        } catch {
            return nil
        }
    }

    // MARK: - 2. Runaway Project Build Caches (.turbo/cache, .next/cache, etc.)

    private static let skippedTraversalDirectoryNames: Set<String> = [
        "node_modules", ".git", ".hg", ".svn", ".turbo", ".next", ".nuxt",
        ".parcel-cache", ".angular", ".svelte-kit", ".playwright-cli", "output",
        "dist", "build", "target", ".build", "Pods", "DerivedData",
        ".venv", "venv", "__pycache__", "Library", ".Trash", "Movies", "Pictures", "Music"
    ]

    private static let skippedTraversalSuffixes: [String] = [
        ".app", ".photoslibrary", ".xcodeproj", ".xcworkspace", ".framework", ".bundle", ".simruntime"
    ]

    private struct CacheProbeSpec {
        let relativePath: String
        let kind: ProjectBuildCacheKind
        let requiresPackageMarker: Bool
    }

    private static let projectCacheProbes: [CacheProbeSpec] = [
        CacheProbeSpec(relativePath: ".turbo/cache", kind: .turborepoCache, requiresPackageMarker: true),
        CacheProbeSpec(relativePath: ".next/cache", kind: .nextjsCache, requiresPackageMarker: true),
        CacheProbeSpec(relativePath: "node_modules/.vite", kind: .viteCache, requiresPackageMarker: true),
        CacheProbeSpec(relativePath: "node_modules/.cache", kind: .nodeModulesCache, requiresPackageMarker: true),
        CacheProbeSpec(relativePath: ".parcel-cache", kind: .parcelCache, requiresPackageMarker: true),
        CacheProbeSpec(relativePath: ".nuxt/.cache", kind: .nuxtCache, requiresPackageMarker: true),
        CacheProbeSpec(relativePath: ".angular/cache", kind: .angularCache, requiresPackageMarker: true),
        CacheProbeSpec(relativePath: ".playwright-cli/traces", kind: .playwrightArtifacts, requiresPackageMarker: false),
        CacheProbeSpec(relativePath: "output/playwright", kind: .playwrightArtifacts, requiresPackageMarker: true)
    ]

    private func scanProjectBuildCaches(now: Date) -> [ProjectBuildCacheTrapItem] {
        let home = configuration.homeDirectory
        guard let homeStat = Self.lstatInfo(at: home.path),
              (homeStat.st_mode & S_IFMT) == S_IFDIR else {
            return []
        }
        let expectedDevice = homeStat.st_dev

        let defaultRoots: [URL] = [
            "Documents", "Developer", "Projects", "Code", "Workspace", "repos", "Desktop"
        ].map { home.appendingPathComponent($0, isDirectory: true).standardizedFileURL }

        let roots = configuration.customWorkspaceRoots ?? defaultRoots
        var visitedDirs = 0
        var seenProjectPaths = Set<String>()
        var seenCachePaths = Set<String>()
        var found: [ProjectBuildCacheTrapItem] = []

        for root in roots {
            guard Self.canReadDirectoryWithoutViolation(at: root.path),
                  let rootStat = Self.lstatInfo(at: root.path),
                  (rootStat.st_mode & S_IFMT) == S_IFDIR,
                  rootStat.st_dev == expectedDevice else {
                continue
            }

            var queue: [(url: URL, depth: Int)] = [(root, 0)]
            var cursor = 0

            while cursor < queue.count, visitedDirs < configuration.maximumProjectDirectoriesVisited {
                let current = queue[cursor]
                cursor += 1
                visitedDirs += 1

                let projectPath = current.url.path
                if seenProjectPaths.insert(projectPath).inserted {
                    inspectCandidateProjectDirectory(
                        current.url,
                        expectedDevice: expectedDevice,
                        now: now,
                        seenCachePaths: &seenCachePaths,
                        results: &found
                    )
                }

                guard current.depth < configuration.maximumProjectDepth else { continue }

                guard let dirPtr = opendir(projectPath) else { continue }
                defer { closedir(dirPtr) }

                var childNames: [String] = []
                while let entry = readdir(dirPtr) {
                    let name = withUnsafePointer(to: entry.pointee.d_name) {
                        $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) {
                            String(cString: $0)
                        }
                    }
                    if name == "." || name == ".." { continue }
                    // Allow `.worktrees` so active developer worktrees are also checked, skip other hidden folders
                    if name.hasPrefix(".") && name != ".worktrees" { continue }
                    if Self.skippedTraversalDirectoryNames.contains(name) { continue }
                    let lowered = name.lowercased()
                    if Self.skippedTraversalSuffixes.contains(where: { lowered.hasSuffix($0) }) { continue }

                    let dType = Int32(entry.pointee.d_type)
                    if dType != DT_DIR && dType != DT_UNKNOWN { continue }
                    childNames.append(name)
                }

                for name in childNames.sorted() {
                    let childURL = current.url.appendingPathComponent(name, isDirectory: true).standardizedFileURL
                    guard let cStat = Self.lstatInfo(at: childURL.path),
                          (cStat.st_mode & S_IFMT) == S_IFDIR,
                          cStat.st_dev == expectedDevice else {
                        continue
                    }
                    queue.append((childURL, current.depth + 1))
                }
            }
        }

        return found.sorted { lhs, rhs in
            if lhs.allocatedBytes != rhs.allocatedBytes {
                return lhs.allocatedBytes > rhs.allocatedBytes
            }
            return lhs.cachePath < rhs.cachePath
        }
    }

    private func inspectCandidateProjectDirectory(
        _ projectURL: URL,
        expectedDevice: dev_t,
        now: Date,
        seenCachePaths: inout Set<String>,
        results: inout [ProjectBuildCacheTrapItem]
    ) {
        let hasJSProjectMarker = Self.regularFileExists(at: projectURL.appendingPathComponent("package.json").path)
            || Self.regularFileExists(at: projectURL.appendingPathComponent("turbo.json").path)
            || Self.regularFileExists(at: projectURL.appendingPathComponent("pnpm-workspace.yaml").path)
            || Self.regularFileExists(at: projectURL.appendingPathComponent("angular.json").path)

        for spec in Self.projectCacheProbes {
            if spec.requiresPackageMarker && !hasJSProjectMarker {
                continue
            }
            let cacheURL = spec.relativePath
                .split(separator: "/")
                .reduce(projectURL) { $0.appendingPathComponent(String($1), isDirectory: true) }
                .standardizedFileURL

            // Ensure every intermediate component is a non-symlink directory on the same device
            guard Self.verifyNonSymlinkSubpath(from: projectURL, to: cacheURL, expectedDevice: expectedDevice) else {
                continue
            }
            guard !seenCachePaths.contains(cacheURL.path),
                  let cacheStat = Self.lstatInfo(at: cacheURL.path),
                  (cacheStat.st_mode & S_IFMT) == S_IFDIR,
                  cacheStat.st_uid == getuid() else {
                continue
            }

            let dirMod = Self.modificationDate(from: cacheStat)
            if now.timeIntervalSince(dirMod) < configuration.minimumProjectCacheIdleSeconds {
                continue
            }

            let metrics = Self.measureDirectoryAllocatedBytes(
                at: cacheURL.path,
                expectedDevice: expectedDevice,
                maximumEntries: 120_000
            )
            let effectiveLatest = metrics.latestModifiedAt ?? dirMod
            if now.timeIntervalSince(effectiveLatest) < configuration.minimumProjectCacheIdleSeconds {
                continue
            }
            guard metrics.allocatedBytes >= configuration.minimumProjectCacheBytes else {
                continue
            }

            seenCachePaths.insert(cacheURL.path)
            results.append(
                ProjectBuildCacheTrapItem(
                    id: cacheURL.path,
                    projectName: projectURL.lastPathComponent,
                    projectPath: projectURL.path,
                    cachePath: cacheURL.path,
                    kind: spec.kind,
                    allocatedBytes: metrics.allocatedBytes,
                    lastModifiedAt: effectiveLatest
                )
            )
        }
    }

    // MARK: - 3. Uninstalled App / Game Leftover Data in ~/Library/Application Support

    public static let skippedAppSupportFolderNames: Set<String> = [
        "apple", "addressbook", "callhistorydb", "callhistorytransactions",
        "clouddocs", "mobilesync", "knowledge", "differentialprivacy",
        "fileprovider", "facetime", "crashreporter", "icdd", "syncservices",
        "caches", "logs", "cef", "webkit",
        "google", "bravesoftware", "microsoft edge", "firefox", "mozilla", "arc", "vivaldi", "orion",
        "claude", "claude-3p", "codex", "cursor", "windsurf", "opencode", "gemini",
        "cleannest", "com.zone.cleannest", "com.apple.container",
        "docker", "com.docker.docker", "homebrew"
    ]

    private static let reverseDNSTLDs: Set<String> = [
        "com", "net", "org", "io", "app", "dev", "me", "cn", "tv", "ai", "co", "cc", "gg", "xyz", "studio", "tech"
    ]

    private static let knownHeavyAppSupportNames: [String: String] = [
        "com.netease.yysls.launcher": "《燕云十六声》游戏启动器数据包",
        "com.netease.yysls": "《燕云十六声》本地游戏资源",
        "com.mihoyo.launcher": "米哈游启动器本地游戏资源",
        "com.cognosphere.hyp": "HoYoPlay 本地游戏资源",
        "steam": "Steam 本地游戏库与缓存",
        "com.valvesoftware.steam": "Steam 本地游戏库与缓存",
        "epic": "Epic Games 本地游戏包",
        "com.epicgames.epicgameslauncher": "Epic Games 启动器与游戏包",
        "crossover": "CrossOver Windows 容器瓶数据",
        "com.codeweavers.crossover": "CrossOver Windows 容器瓶数据",
        "whisky": "Whisky Windows 游戏容器数据",
        "com.isaacmarovitz.whisky": "Whisky Windows 游戏容器数据",
        "playcover": "PlayCover iOS 应用与游戏包",
        "io.playcover.playcover": "PlayCover iOS 应用与游戏包"
    ]

    private func scanOrphanedAppSupport(
        installedIndex: InstalledAppIndex,
        activeBundles: Set<String>
    ) -> [OrphanedAppSupportTrapItem] {
        let appSupport = configuration.homeDirectory
            .appendingPathComponent("Library/Application Support", isDirectory: true)
            .standardizedFileURL
        let currentUID = getuid()
        guard Self.canReadDirectoryWithoutViolation(at: appSupport.path),
              let rootStat = Self.lstatInfo(at: appSupport.path),
              (rootStat.st_mode & S_IFMT) == S_IFDIR else {
            return []
        }

        let children = (try? FileManager.default.contentsOfDirectory(
            at: appSupport,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []

        var items: [OrphanedAppSupportTrapItem] = []

        for child in children {
            let folderName = child.lastPathComponent
            let lowered = folderName.lowercased()
            if lowered.hasPrefix("com.apple.") || lowered.hasPrefix("group.com.apple.") {
                continue
            }
            if Self.skippedAppSupportFolderNames.contains(lowered) {
                continue
            }
            if lowered.hasPrefix("@") {
                continue
            }

            let cleanChild = child.standardizedFileURL
            guard let info = Self.lstatInfo(at: cleanChild.path),
                  (info.st_mode & S_IFMT) == S_IFDIR,
                  info.st_uid == currentUID,
                  info.st_dev == rootStat.st_dev else {
                continue
            }

            let isInstalled = installedIndex.matchesAppSupportFolder(folderName)
                || activeBundles.contains(lowered)

            // Without Full Disk Access, NEVER open installed apps' Application Support folders
            // (avoids triggering per-app NSAppDataUsageDescription dialogs).
            if isInstalled && !configuration.hasFullDiskAccess {
                continue
            }

            guard Self.canReadDirectoryWithoutViolation(at: cleanChild.path) else {
                continue
            }

            let threshold = isInstalled
                ? configuration.minimumHugeInstalledAppSupportBytes
                : configuration.minimumOrphanAppSupportBytes

            let metrics = Self.measureDirectoryAllocatedBytes(
                at: cleanChild.path,
                expectedDevice: rootStat.st_dev,
                maximumEntries: 150_000
            )
            guard metrics.allocatedBytes >= threshold else { continue }

            let latestMod = metrics.latestModifiedAt ?? Self.modificationDate(from: info)
            let friendlyName = Self.knownHeavyAppSupportNames[lowered]
                ?? installedIndex.displayName(forFolder: folderName)
                ?? Self.humanizeAppSupportFolderName(folderName)

            items.append(
                OrphanedAppSupportTrapItem(
                    id: cleanChild.path,
                    folderName: folderName,
                    displayName: friendlyName,
                    directoryPath: cleanChild.path,
                    allocatedBytes: metrics.allocatedBytes,
                    lastModifiedAt: latestMod,
                    isConfirmedUninstalled: !isInstalled
                )
            )
        }

        return items.sorted { lhs, rhs in
            if lhs.isConfirmedUninstalled != rhs.isConfirmedUninstalled {
                return lhs.isConfirmedUninstalled && !rhs.isConfirmedUninstalled
            }
            if lhs.allocatedBytes != rhs.allocatedBytes {
                return lhs.allocatedBytes > rhs.allocatedBytes
            }
            return lhs.folderName < rhs.folderName
        }
    }

    // MARK: - 4. ~/.Trash Pending Space Evidence

    private func inspectTrashEvidence() -> TrashPendingSpaceEvidence {
        let trashURL = configuration.homeDirectory
            .appendingPathComponent(".Trash", isDirectory: true)
            .standardizedFileURL
        guard let statInfo = Self.lstatInfo(at: trashURL.path),
              (statInfo.st_mode & S_IFMT) == S_IFDIR else {
            return TrashPendingSpaceEvidence(
                measuredTrashBytes: nil,
                measuredItemCount: 0,
                recentCleanNestMovedBytes: configuration.recentCleanNestMovedBytes,
                trashIsTCCRestricted: false
            )
        }

        guard let dirPtr = opendir(trashURL.path) else {
            let err = errno
            let restricted = (err == EPERM || err == EACCES)
            return TrashPendingSpaceEvidence(
                measuredTrashBytes: nil,
                measuredItemCount: 0,
                recentCleanNestMovedBytes: configuration.recentCleanNestMovedBytes,
                trashIsTCCRestricted: restricted
            )
        }

        var topItemCount = 0
        while let entry = readdir(dirPtr) {
            let name = withUnsafePointer(to: entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) {
                    String(cString: $0)
                }
            }
            if name == "." || name == ".." || name == ".DS_Store" || name == ".localized" { continue }
            topItemCount += 1
        }
        closedir(dirPtr)

        if topItemCount == 0 {
            return TrashPendingSpaceEvidence(
                measuredTrashBytes: 0,
                measuredItemCount: 0,
                recentCleanNestMovedBytes: 0,
                trashIsTCCRestricted: false
            )
        }

        let metrics = Self.measureDirectoryAllocatedBytes(
            at: trashURL.path,
            expectedDevice: statInfo.st_dev,
            maximumEntries: 120_000
        )
        let effectiveMeasuredBytes = metrics.isComplete
            ? metrics.allocatedBytes
            : max(metrics.allocatedBytes, configuration.recentCleanNestMovedBytes)
        return TrashPendingSpaceEvidence(
            measuredTrashBytes: effectiveMeasuredBytes,
            measuredItemCount: topItemCount,
            recentCleanNestMovedBytes: configuration.recentCleanNestMovedBytes,
            trashIsTCCRestricted: false
        )
    }

    // MARK: - Installed App Index & Helpers

    private struct InstalledAppIndex {
        var exactBundleIDs: Set<String> = []
        var reverseDNS3SegmentPrefixes: Set<String> = []
        var normalizedNames: Set<String> = []
        var bundleDisplayNames: [String: String] = [:]

        func matchesAppSupportFolder(_ folderName: String) -> Bool {
            let lowered = folderName.lowercased()
            if exactBundleIDs.contains(lowered) {
                return true
            }
            for bid in exactBundleIDs {
                if lowered.hasPrefix(bid + ".") || bid.hasPrefix(lowered + ".") {
                    return true
                }
            }
            let segments = lowered.split(separator: ".").map(String.init)
            if segments.count >= 3, let first = segments.first, HiddenSpaceTrapScanner.reverseDNSTLDs.contains(first) {
                let prefix3 = segments.prefix(3).joined(separator: ".")
                return reverseDNS3SegmentPrefixes.contains(prefix3)
            }

            let norm = Self.normalizeToken(folderName)
            guard norm.count >= 3 else { return false }
            if normalizedNames.contains(norm) { return true }
            return normalizedNames.contains { appNorm in
                appNorm.count >= 4 && (norm.hasPrefix(appNorm) || appNorm.hasPrefix(norm))
            }
        }

        func displayName(forFolder folderName: String) -> String? {
            let lowered = folderName.lowercased()
            if let exact = bundleDisplayNames[lowered] { return exact }
            for (bid, name) in bundleDisplayNames {
                if lowered.hasPrefix(bid + ".") { return name }
            }
            return nil
        }

        static func normalizeToken(_ raw: String) -> String {
            String(raw.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
        }
    }

    private func buildInstalledAppIndex() -> InstalledAppIndex {
        let defaultAppDirs: [URL] = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/Applications/Utilities", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Volumes/Preboot/Cryptexes/App/System/Applications", isDirectory: true),
            configuration.homeDirectory.appendingPathComponent("Applications", isDirectory: true)
        ]
        let dirs = configuration.installedApplicationDirectories ?? defaultAppDirs
        var index = InstalledAppIndex()

        for dir in dirs {
            let entries = (try? FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )) ?? []
            for entry in entries {
                if entry.pathExtension.lowercased() == "app" {
                    recordInstalledBundle(entry, into: &index)
                } else {
                    // Check one subfolder level (e.g. /Applications/Setapp/*.app)
                    var isDir: ObjCBool = false
                    if FileManager.default.fileExists(atPath: entry.path, isDirectory: &isDir), isDir.boolValue {
                        let subApps = (try? FileManager.default.contentsOfDirectory(
                            at: entry,
                            includingPropertiesForKeys: nil,
                            options: [.skipsHiddenFiles]
                        )) ?? []
                        for sub in subApps where sub.pathExtension.lowercased() == "app" {
                            recordInstalledBundle(sub, into: &index)
                        }
                    }
                }
            }
        }
        return index
    }

    private func recordInstalledBundle(_ appURL: URL, into index: inout InstalledAppIndex) {
        let stem = appURL.deletingPathExtension().lastPathComponent
        let normStem = InstalledAppIndex.normalizeToken(stem)
        if !normStem.isEmpty {
            index.normalizedNames.insert(normStem)
        }

        let plistURL = appURL.appendingPathComponent("Contents/Info.plist", isDirectory: false)
        guard let data = try? Data(contentsOf: plistURL),
              data.count <= 512 * 1_024,
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return
        }

        let displayName = (plist["CFBundleDisplayName"] as? String)
            ?? (plist["CFBundleName"] as? String)
            ?? stem
        for rawName in [plist["CFBundleDisplayName"] as? String, plist["CFBundleName"] as? String] {
            if let rawName {
                let norm = InstalledAppIndex.normalizeToken(rawName)
                if !norm.isEmpty { index.normalizedNames.insert(norm) }
            }
        }

        if let bid = (plist["CFBundleIdentifier"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !bid.isEmpty {
            let lowered = bid.lowercased()
            index.exactBundleIDs.insert(lowered)
            index.bundleDisplayNames[lowered] = displayName
            let segs = lowered.split(separator: ".").map(String.init)
            if segs.count >= 3, let first = segs.first, Self.reverseDNSTLDs.contains(first) {
                index.reverseDNS3SegmentPrefixes.insert(segs.prefix(3).joined(separator: "."))
            }
            if let lastSeg = segs.last {
                let normLast = InstalledAppIndex.normalizeToken(lastSeg)
                if normLast.count >= 4 {
                    index.normalizedNames.insert(normLast)
                }
            }
        }
    }

    private static func activeProcessBundleHints(installedIndex: InstalledAppIndex) -> Set<String> {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size: Int = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        let count = size / MemoryLayout<kinfo_proc>.stride + 32
        var procs = [kinfo_proc](repeating: kinfo_proc(), count: count)
        var actual = count * MemoryLayout<kinfo_proc>.stride
        guard procs.withUnsafeMutableBytes({ sysctl(&mib, 4, $0.baseAddress, &actual, nil, 0) }) == 0 else {
            return []
        }

        let total = min(count, actual / MemoryLayout<kinfo_proc>.stride)
        var active = Set<String>()
        var pathBuf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)

        for idx in 0..<total {
            let pid = procs[idx].kp_proc.p_pid
            guard pid > 0 else { continue }
            let ret = proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count))
            guard ret > 0 else { continue }
            let path = String(cString: pathBuf)
            if let range = path.range(of: ".app/") {
                let appPath = String(path[..<range.upperBound].dropLast())
                let plistURL = URL(fileURLWithPath: appPath).appendingPathComponent("Contents/Info.plist")
                if let data = try? Data(contentsOf: plistURL),
                   data.count <= 256 * 1_024,
                   let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                   let bid = dict["CFBundleIdentifier"] as? String {
                    active.insert(bid.lowercased())
                }
            }
        }
        return active
    }

    private static func friendlyBundleDisplayName(
        bundleID: String,
        installedIndex: InstalledAppIndex
    ) -> String {
        let lowered = bundleID.lowercased()
        let wellKnown: [String: String] = [
            "com.google.chrome": "Google Chrome",
            "com.google.chrome.canary": "Google Chrome Canary",
            "com.microsoft.edgemac": "Microsoft Edge",
            "com.brave.browser": "Brave 浏览器",
            "company.thebrowser.browser": "Arc 浏览器",
            "com.todesktop.230313mzl4w4u92": "Cursor"
        ]
        if let known = wellKnown[lowered] { return known }
        if let installed = installedIndex.displayName(forFolder: bundleID) { return installed }
        return bundleID.split(separator: ".").last.map(String.init) ?? bundleID
    }

    private static func humanizeAppSupportFolderName(_ folderName: String) -> String {
        let segments = folderName.split(separator: ".").map(String.init)
        if segments.count >= 3, let first = segments.first?.lowercased(), reverseDNSTLDs.contains(first) {
            let meaningful = segments.dropFirst().joined(separator: " · ")
            return CoreText.format("%@ 应用数据 (%@)", "\(meaningful)", "\(folderName)")
        }
        return CoreText.format("%@ 应用数据", "\(folderName)")
    }

    // MARK: - Low-level Safe POSIX & FTS Helpers

    private struct DirectoryMetrics {
        let allocatedBytes: Int64
        let latestModifiedAt: Date?
        let isComplete: Bool
    }

    private static func measureDirectoryAllocatedBytes(
        at path: String,
        expectedDevice: dev_t,
        maximumEntries: Int
    ) -> DirectoryMetrics {
        guard let cStr = strdup(path) else {
            return DirectoryMetrics(allocatedBytes: 0, latestModifiedAt: nil, isComplete: false)
        }
        defer { free(cStr) }

        var argv: [UnsafeMutablePointer<CChar>?] = [cStr, nil]
        guard let fts = fts_open(&argv, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else {
            return DirectoryMetrics(allocatedBytes: 0, latestModifiedAt: nil, isComplete: false)
        }
        defer { fts_close(fts) }

        var seenInodes = Set<UInt64>()
        var totalAllocated: Int64 = 0
        var latestMod: Date?
        var visited = 0
        var complete = true

        while let ent = fts_read(fts) {
            visited += 1
            if visited > maximumEntries {
                complete = false
                break
            }
            let info = Int32(ent.pointee.fts_info)
            switch info {
            case FTS_F:
                guard let sp = ent.pointee.fts_statp else { continue }
                guard sp.pointee.st_dev == expectedDevice else { continue }
                let ino = UInt64(sp.pointee.st_ino)
                if seenInodes.insert(ino).inserted {
                    totalAllocated += max(0, Int64(sp.pointee.st_blocks) * 512)
                }
                let mod = modificationDate(from: sp.pointee)
                if latestMod == nil || mod > latestMod! {
                    latestMod = mod
                }
            case FTS_SL, FTS_SLNONE:
                continue
            default:
                continue
            }
        }
        return DirectoryMetrics(allocatedBytes: totalAllocated, latestModifiedAt: latestMod, isComplete: complete)
    }

    private static func verifyNonSymlinkSubpath(
        from ancestor: URL,
        to descendant: URL,
        expectedDevice: dev_t
    ) -> Bool {
        let baseComponents = ancestor.standardizedFileURL.pathComponents
        let targetComponents = descendant.standardizedFileURL.pathComponents
        guard targetComponents.count > baseComponents.count,
              Array(targetComponents.prefix(baseComponents.count)) == baseComponents else {
            return false
        }
        var current = ancestor.standardizedFileURL
        for comp in targetComponents.dropFirst(baseComponents.count) {
            current.appendPathComponent(comp, isDirectory: true)
            guard let st = lstatInfo(at: current.path),
                  (st.st_mode & S_IFMT) == S_IFDIR,
                  st.st_dev == expectedDevice else {
                return false
            }
        }
        return true
    }

    private static func canReadDirectoryWithoutViolation(at path: String) -> Bool {
        guard let dir = opendir(path) else { return false }
        closedir(dir)
        return true
    }

    private static func regularFileExists(at path: String) -> Bool {
        guard let st = lstatInfo(at: path) else { return false }
        return (st.st_mode & S_IFMT) == S_IFREG
    }

    private static func lstatInfo(at path: String) -> stat? {
        var info = stat()
        guard path.withCString({ lstat($0, &info) }) == 0 else { return nil }
        return info
    }

    private static func modificationDate(from info: stat) -> Date {
        Date(
            timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)
                + TimeInterval(info.st_mtimespec.tv_nsec) / 1_000_000_000
        )
    }
}

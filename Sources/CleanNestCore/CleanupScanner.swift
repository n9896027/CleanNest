import Darwin
import Foundation
import os

public struct CleanupRuleScanResult: Sendable {
    public let candidates: [CleanupCandidate]
    public let insights: CleanupScanInsights
    public let roots: [CleanupScanRootEvidence]
    public let issues: [CleanupScanIssue]
    public let protectedHotArtifacts: [ProjectArtifactHotNotice]

    public init(
        candidates: [CleanupCandidate],
        insights: CleanupScanInsights,
        roots: [CleanupScanRootEvidence],
        issues: [CleanupScanIssue] = [],
        protectedHotArtifacts: [ProjectArtifactHotNotice] = []
    ) {
        self.candidates = candidates
        self.insights = insights
        self.roots = roots
        self.issues = issues
        self.protectedHotArtifacts = protectedHotArtifacts
    }
}

public struct CleanupScanner: Sendable {
    public static let npmCacheDisplayName = "npm 下载缓存"
    public static let npmCacheDetail = "用途：npm 在安装、更新依赖或 CLI 工具时下载并留存的包压缩包和注册表元数据；不是项目源码，也不是已安装包或程序本体。清理不会卸载现有内容，以后需要相同包时会重新下载。"

    private struct Rule: Sendable {
        let name: String
        let root: URL
        let kind: CleanupKind
        let minimumAgeDays: Int
        let allowedExtensions: Set<String>?
        let recommended: Bool
        let detail: String
        let maximumChildren: Int
        let checksNestedLatestModificationDate: Bool

        init(
            name: String,
            root: URL,
            kind: CleanupKind,
            minimumAgeDays: Int,
            allowedExtensions: Set<String>?,
            recommended: Bool,
            detail: String,
            maximumChildren: Int,
            checksNestedLatestModificationDate: Bool = false
        ) {
            self.name = name
            self.root = root
            self.kind = kind
            self.minimumAgeDays = minimumAgeDays
            self.allowedExtensions = allowedExtensions
            self.recommended = recommended
            self.detail = detail
            self.maximumChildren = maximumChildren
            self.checksNestedLatestModificationDate = checksNestedLatestModificationDate
        }
    }

    public let homeDirectory: URL

    public init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.homeDirectory = homeDirectory.standardizedFileURL
    }

    public var xcodeArchivesRoot: URL {
        homeDirectory
            .appendingPathComponent("Library/Developer/Xcode/Archives", isDirectory: true)
            .standardizedFileURL
    }

    public func ruleRoots(includeApplicationCaches: Bool = true) -> [URL] {
        Self.makeRules(
            homeDirectory: homeDirectory,
            includeApplicationCaches: includeApplicationCaches
        ).map { $0.root.standardizedFileURL } + [xcodeArchivesRoot]
    }

    private static func makeRules(
        homeDirectory: URL,
        includeApplicationCaches: Bool
    ) -> [Rule] {
        var rules = [
            Rule(
                name: "Xcode DerivedData",
                root: homeDirectory.appendingPathComponent("Library/Developer/Xcode/DerivedData", isDirectory: true),
                kind: .developer,
                minimumAgeDays: 7,
                allowedExtensions: nil,
                recommended: true,
                detail: "Xcode 会在需要时重新生成",
                maximumChildren: 250
            ),
            Rule(
                name: "Xcode iOS DeviceSupport",
                root: homeDirectory.appendingPathComponent("Library/Developer/Xcode/iOS DeviceSupport", isDirectory: true),
                kind: .developer,
                minimumAgeDays: 30,
                allowedExtensions: nil,
                recommended: false,
                detail: "iOS 真机调试符号支持文件；移除后再次连接相同系统版本设备时 Xcode 会重新准备",
                maximumChildren: 100
            ),
            Rule(
                name: "Xcode watchOS DeviceSupport",
                root: homeDirectory.appendingPathComponent("Library/Developer/Xcode/watchOS DeviceSupport", isDirectory: true),
                kind: .developer,
                minimumAgeDays: 30,
                allowedExtensions: nil,
                recommended: false,
                detail: "watchOS 真机调试符号支持文件；移除后再次连接相同系统版本设备时 Xcode 会重新准备",
                maximumChildren: 100
            ),
            Rule(
                name: "Xcode tvOS DeviceSupport",
                root: homeDirectory.appendingPathComponent("Library/Developer/Xcode/tvOS DeviceSupport", isDirectory: true),
                kind: .developer,
                minimumAgeDays: 30,
                allowedExtensions: nil,
                recommended: false,
                detail: "tvOS 真机调试符号支持文件；移除后再次连接相同系统版本设备时 Xcode 会重新准备",
                maximumChildren: 100
            ),
            Rule(
                name: "Homebrew 缓存",
                root: homeDirectory.appendingPathComponent("Library/Caches/Homebrew", isDirectory: true),
                kind: .packageManager,
                minimumAgeDays: 7,
                allowedExtensions: nil,
                recommended: true,
                detail: "Homebrew 下载缓存，可重新获取",
                maximumChildren: 250
            ),
            Rule(
                name: "SwiftPM 缓存",
                root: homeDirectory.appendingPathComponent("Library/Caches/org.swift.swiftpm", isDirectory: true),
                kind: .packageManager,
                minimumAgeDays: 14,
                allowedExtensions: nil,
                recommended: false,
                detail: "Swift Package Manager 下载与镜像缓存，不含项目源码；下次解析依赖时可重新下载",
                maximumChildren: 150,
                checksNestedLatestModificationDate: true
            ),
            Rule(
                name: "npm 缓存",
                root: homeDirectory.appendingPathComponent(".npm/_cacache", isDirectory: true),
                kind: .packageManager,
                minimumAgeDays: 14,
                allowedExtensions: nil,
                recommended: false,
                detail: Self.npmCacheDetail,
                maximumChildren: 100,
                checksNestedLatestModificationDate: true
            ),
            Rule(
                name: "Bun 缓存",
                root: homeDirectory.appendingPathComponent(".bun/install/cache", isDirectory: true),
                kind: .packageManager,
                minimumAgeDays: 14,
                allowedExtensions: nil,
                recommended: false,
                detail: "Bun 包管理器全局安装缓存，不含项目源码；下次安装依赖时可重新下载",
                maximumChildren: 250,
                checksNestedLatestModificationDate: true
            ),
            Rule(
                name: "Yarn 缓存",
                root: homeDirectory.appendingPathComponent("Library/Caches/Yarn", isDirectory: true),
                kind: .packageManager,
                minimumAgeDays: 14,
                allowedExtensions: nil,
                recommended: false,
                detail: "Yarn 包管理器下载缓存，不含项目源码；下次安装依赖时可重新下载",
                maximumChildren: 250,
                checksNestedLatestModificationDate: true
            ),
            Rule(
                name: "pip 缓存",
                root: homeDirectory.appendingPathComponent(".cache/pip", isDirectory: true),
                kind: .packageManager,
                minimumAgeDays: 14,
                allowedExtensions: nil,
                recommended: false,
                detail: "pip 下载缓存，清理后可能重新下载",
                maximumChildren: 100
            ),
            Rule(
                name: "Playwright 浏览器缓存",
                root: homeDirectory.appendingPathComponent("Library/Caches/ms-playwright", isDirectory: true),
                kind: .developer,
                minimumAgeDays: 14,
                allowedExtensions: nil,
                recommended: false,
                detail: "Playwright 下载的测试浏览器副本；活跃浏览器会被占用预检保护，后续需要时可重新下载",
                maximumChildren: 100
            ),
            Rule(
                name: "Cargo 下载缓存",
                root: homeDirectory.appendingPathComponent(".cargo/registry/cache", isDirectory: true),
                kind: .packageManager,
                minimumAgeDays: 14,
                allowedExtensions: nil,
                recommended: false,
                detail: "Rust Cargo 下载的 crate 压缩包缓存，不含项目源码；后续构建需要时会重新下载",
                maximumChildren: 150
            ),
            Rule(
                name: "CocoaPods 缓存",
                root: homeDirectory.appendingPathComponent("Library/Caches/CocoaPods", isDirectory: true),
                kind: .packageManager,
                minimumAgeDays: 14,
                allowedExtensions: nil,
                recommended: false,
                detail: "CocoaPods 下载缓存，清理后首次安装依赖可能重新下载",
                maximumChildren: 150
            ),
            Rule(
                name: "应用日志",
                root: homeDirectory.appendingPathComponent("Library/Logs", isDirectory: true),
                kind: .logs,
                minimumAgeDays: 30,
                allowedExtensions: nil,
                recommended: false,
                detail: "应用或服务日志 · 用于运行记录与故障排查",
                maximumChildren: 250
            )
        ]

        if includeApplicationCaches {
            rules.append(
                Rule(
                    name: "应用缓存",
                    root: homeDirectory.appendingPathComponent("Library/Caches", isDirectory: true),
                    kind: .appCache,
                    minimumAgeDays: 30,
                    allowedExtensions: nil,
                    recommended: false,
                    detail: "应用缓存；运行中的 App 可能立即重建",
                    maximumChildren: 350
                )
            )
        }
        return rules
    }

    public func scan(includeApplicationCaches: Bool = false) async -> [CleanupCandidate] {
        await scanWithEvidence(includeApplicationCaches: includeApplicationCaches).candidates
    }

    public func scanWithEvidence(
        includeApplicationCaches: Bool = false
    ) async -> CleanupRuleScanResult {
        let homeDirectory = self.homeDirectory
        let worker = Task.detached(priority: .userInitiated) {
            let now = Date()
            let day: TimeInterval = 86_400
            let rules = Self.makeRules(
                homeDirectory: homeDirectory,
                includeApplicationCaches: includeApplicationCaches
            )

            var candidates: [CleanupCandidate] = []
            let roots = rules.map {
                CleanupScanRootEvidence(
                    name: $0.name,
                    url: $0.root,
                    homeDirectory: homeDirectory
                )
            }
            var examinedItemCount = 0
            var skippedSymbolicLinks = 0
            var skippedPackages = 0
            var skippedUnreadableItems = 0
            var skippedUnsafeRoots = 0
            var reachedFileLimit = false
            var issues: [CleanupScanIssue] = []
            let libraryCaches = homeDirectory.appendingPathComponent("Library/Caches", isDirectory: true)
                .standardizedFileURL.path
            let dedicatedCacheRoots = rules
                .filter { $0.kind != .appCache && $0.root.standardizedFileURL.path.hasPrefix(libraryCaches + "/") }
                .map { $0.root.standardizedFileURL.path }
            func recordIssue(_ url: URL, _ reason: CleanupScanSkipReason) {
                guard issues.count < CleanupScanIssue.maximumPerScanner else { return }
                issues.append(CleanupScanIssue(url: url, reason: reason))
            }

            ruleLoop: for (rule, evidence) in zip(rules, roots) {
                guard !Task.isCancelled else { break ruleLoop }
                switch evidence.status {
                case .checked:
                    break
                case .unsafe:
                    skippedUnsafeRoots += 1
                    recordIssue(rule.root, .unsafeRoot)
                    continue
                case .unreadable:
                    skippedUnreadableItems += 1
                    recordIssue(rule.root, .unreadable)
                    continue
                case .missing:
                    continue
                }
                let children = FileTree.directChildren(of: rule.root)
                if children.count > rule.maximumChildren {
                    reachedFileLimit = true
                    recordIssue(rule.root, .fileLimit)
                }
                for child in children.prefix(rule.maximumChildren) {
                    guard !Task.isCancelled else { break ruleLoop }
                    if rule.kind == .appCache {
                        let childPath = child.standardizedFileURL.path
                        if dedicatedCacheRoots.contains(where: { dedicated in
                            childPath == dedicated || childPath.hasPrefix(dedicated + "/") || dedicated.hasPrefix(childPath + "/")
                        }) {
                            continue
                        }
                    }
                    examinedItemCount += 1
                    guard let values = try? child.resourceValues(forKeys: [
                        .isSymbolicLinkKey,
                        .isPackageKey,
                        .contentModificationDateKey,
                        .isDirectoryKey
                    ]) else {
                        skippedUnreadableItems += 1
                        recordIssue(child, .unreadable)
                        continue
                    }
                    if values.isSymbolicLink == true {
                        skippedSymbolicLinks += 1
                        recordIssue(child, .symbolicLink)
                        continue
                    }
                    if values.isPackage == true {
                        skippedPackages += 1
                        recordIssue(child, .packageBoundary)
                        continue
                    }
                    if let extensions = rule.allowedExtensions,
                       !extensions.contains(child.pathExtension.lowercased()) {
                        continue
                    }
                    let modified = values.contentModificationDate
                    // 修改时间缺失时失败关闭：无法确认年龄的文件不进入候选。
                    guard let modified else { continue }
                    let isNpmContentCache = child.path.hasSuffix("/.npm/_cacache/content-v2")
                    let inspectNestedMtime = isNpmContentCache || rule.checksNestedLatestModificationDate
                    let metrics = FileTree.metrics(
                        of: child,
                        includeLatestModificationDate: inspectNestedMtime
                    )
                    guard metrics.allocatedBytes > 0 else { continue }
                    // Age gate and displayed date must use the same clock:
                    // nested cache directories can have an old parent mtime while
                    // child files were written recently. Use the newest child.
                    let effectiveModified = inspectNestedMtime
                        ? (metrics.latestModificationDate ?? modified)
                        : modified
                    guard now.timeIntervalSince(effectiveModified) >= Double(rule.minimumAgeDays) * day else {
                        continue
                    }
                    let name = isNpmContentCache
                        ? Self.npmCacheDisplayName
                        : Self.candidateDisplayName(for: child, isDirectory: values.isDirectory == true)
                    candidates.append(
                        CleanupCandidate(
                            name: name,
                            url: child,
                            kind: rule.kind,
                            allocatedBytes: metrics.allocatedBytes,
                            modifiedAt: effectiveModified,
                            isRecommended: rule.recommended,
                            detail: rule.detail
                        )
                    )
                }
            }

            // Scan installed Homebrew download archives (idle >= 24h) that the
            // top-level 7-day Homebrew cache rule would otherwise miss.
            let homebrewCacheRoot = homeDirectory
                .appendingPathComponent("Library/Caches/Homebrew", isDirectory: true)
                .standardizedFileURL
            let brewDownloads = PackageStoreStorageInspector.inspectHomebrewDownloads(
                cacheDirectory: homebrewCacheRoot,
                now: now
            )
            if !brewDownloads.reclaimablePaths.isEmpty {
                let existingPaths = Set(candidates.map { $0.url.standardizedFileURL.path })
                let downloadsParent = homebrewCacheRoot
                    .appendingPathComponent("downloads", isDirectory: true)
                    .standardizedFileURL.path
                let downloadsAlreadyCovered = existingPaths.contains(downloadsParent)
                if !downloadsAlreadyCovered {
                    for path in brewDownloads.reclaimablePaths where !existingPaths.contains(path) {
                        let url = URL(fileURLWithPath: path, isDirectory: false)
                        let metrics = FileTree.metrics(of: url, includeLatestModificationDate: false)
                        guard metrics.allocatedBytes > 0 else { continue }
                        let mod = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                        candidates.append(
                            CleanupCandidate(
                                name: url.lastPathComponent,
                                url: url,
                                kind: .packageManager,
                                allocatedBytes: metrics.allocatedBytes,
                                modifiedAt: mod,
                                isRecommended: true,
                                detail: "Homebrew 已安装软件遗留的下载归档（静置 ≥ 24 小时），移入废纸篓不影响已装软件"
                            )
                        )
                    }
                }
            }

            // Structured manual-review scan for ~/Library/Developer/Xcode/Archives (.xcarchive).
            let archivesRoot = homeDirectory
                .appendingPathComponent("Library/Developer/Xcode/Archives", isDirectory: true)
                .standardizedFileURL
            let archivesEvidence = CleanupScanRootEvidence(
                name: "Xcode 发布归档",
                url: archivesRoot,
                homeDirectory: homeDirectory
            )
            let allRoots = roots + [archivesEvidence]
            switch archivesEvidence.status {
            case .checked:
                let archiveScan = Self.scanXcodeArchives(
                    root: archivesRoot,
                    recordIssue: recordIssue
                )
                candidates.append(contentsOf: archiveScan.candidates)
                examinedItemCount += archiveScan.examinedCount
                skippedSymbolicLinks += archiveScan.skippedSymbolicLinks
                skippedPackages += archiveScan.skippedPackages
                skippedUnreadableItems += archiveScan.skippedUnreadableItems
                if archiveScan.reachedLimit { reachedFileLimit = true }
            case .unsafe:
                skippedUnsafeRoots += 1
                recordIssue(archivesRoot, .unsafeRoot)
            case .unreadable:
                skippedUnreadableItems += 1
                recordIssue(archivesRoot, .unreadable)
            case .missing:
                break
            }

            var seenPaths = Set<String>()
            let uniqueCandidates = candidates.filter {
                seenPaths.insert($0.url.standardizedFileURL.path).inserted
            }

            let sortedCandidates = uniqueCandidates.sorted {
                if $0.kind != $1.kind { return $0.kind.rawValue < $1.kind.rawValue }
                return $0.allocatedBytes > $1.allocatedBytes
            }
            return CleanupRuleScanResult(
                candidates: sortedCandidates,
                insights: CleanupScanInsights(
                    examinedFileCount: examinedItemCount,
                    skippedSymbolicLinkCount: skippedSymbolicLinks,
                    skippedPackageCount: skippedPackages,
                    skippedUnreadableItemCount: skippedUnreadableItems,
                    skippedUnsafeRootCount: skippedUnsafeRoots,
                    reachedFileLimit: reachedFileLimit
                ),
                roots: allRoots,
                issues: issues
            )
        }
        return await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    private struct XcodeArchiveScanOutput {
        let candidates: [CleanupCandidate]
        let examinedCount: Int
        let skippedSymbolicLinks: Int
        let skippedPackages: Int
        let skippedUnreadableItems: Int
        let reachedLimit: Bool
    }

    private static func scanXcodeArchives(
        root: URL,
        maximumArchives: Int = 200,
        recordIssue: (URL, CleanupScanSkipReason) -> Void
    ) -> XcodeArchiveScanOutput {
        var candidates: [CleanupCandidate] = []
        var examinedCount = 0
        var skippedSymbolicLinks = 0
        var skippedPackages = 0
        var skippedUnreadableItems = 0
        var reachedLimit = false

        func inspectArchiveBundle(_ archiveURL: URL) {
            guard !Task.isCancelled else { return }
            guard candidates.count < maximumArchives else {
                reachedLimit = true
                recordIssue(root, .fileLimit)
                return
            }
            var info = stat()
            guard archiveURL.path.withCString({ lstat($0, &info) }) == 0 else {
                skippedUnreadableItems += 1
                recordIssue(archiveURL, .unreadable)
                return
            }
            let fileType = info.st_mode & S_IFMT
            if fileType == S_IFLNK {
                skippedSymbolicLinks += 1
                recordIssue(archiveURL, .symbolicLink)
                return
            }
            guard fileType == S_IFDIR,
                  archiveURL.pathExtension.lowercased() == "xcarchive" else {
                return
            }
            let metrics = FileTree.metrics(
                of: archiveURL,
                skipPackages: false,
                includeLatestModificationDate: false,
                maximumEntries: 100_000,
                stayOnFileSystem: true
            )
            guard metrics.allocatedBytes > 0,
                  let identity = try? CleanupFileIdentity.captureDirectory(at: archiveURL) else {
                return
            }
            let evidence = parseXcodeArchiveMetadata(at: archiveURL)
            let versionPart = evidence.formattedVersion.map { "v\($0)" } ?? "版本未知"
            let dsymPart = evidence.containsDSYMs
                ? "含 dSYM 调试符号 · 删除将影响该版本崩溃符号化"
                : "包含发布归档产物 · 删除前请确认崩溃符号化需求"
            let displayName = evidence.formattedVersion.map { "\(evidence.appName) \($0)" } ?? evidence.appName
            candidates.append(
                CleanupCandidate(
                    name: displayName,
                    url: archiveURL.standardizedFileURL,
                    kind: .xcodeArchive,
                    allocatedBytes: metrics.allocatedBytes,
                    modifiedAt: evidence.creationDate ?? identity.modifiedAt,
                    isRecommended: false,
                    detail: "\(versionPart) · \(dsymPart)",
                    fileIdentity: identity,
                    xcodeArchiveEvidence: evidence
                )
            )
        }

        let topChildren = FileTree.directChildren(of: root)
        for child in topChildren.prefix(250) {
            guard !Task.isCancelled else { break }
            examinedCount += 1
            var info = stat()
            guard child.path.withCString({ lstat($0, &info) }) == 0 else {
                skippedUnreadableItems += 1
                recordIssue(child, .unreadable)
                continue
            }
            let fileType = info.st_mode & S_IFMT
            if fileType == S_IFLNK {
                skippedSymbolicLinks += 1
                recordIssue(child, .symbolicLink)
                continue
            }
            guard fileType == S_IFDIR else { continue }
            if child.pathExtension.lowercased() == "xcarchive" {
                inspectArchiveBundle(child)
                continue
            }
            if (try? child.resourceValues(forKeys: [.isPackageKey]).isPackage) == true {
                skippedPackages += 1
                recordIssue(child, .packageBoundary)
                continue
            }
            // Typical Xcode layout: ~/Library/Developer/Xcode/Archives/YYYY-MM-DD/*.xcarchive
            let nested = FileTree.directChildren(of: child)
            for item in nested.prefix(100) {
                guard !Task.isCancelled else { break }
                examinedCount += 1
                if item.pathExtension.lowercased() == "xcarchive" {
                    inspectArchiveBundle(item)
                } else {
                    var nestedInfo = stat()
                    if item.path.withCString({ lstat($0, &nestedInfo) }) == 0,
                       (nestedInfo.st_mode & S_IFMT) == S_IFLNK {
                        skippedSymbolicLinks += 1
                        recordIssue(item, .symbolicLink)
                    }
                }
            }
        }
        if topChildren.count > 250 {
            reachedLimit = true
            recordIssue(root, .fileLimit)
        }

        return XcodeArchiveScanOutput(
            candidates: candidates,
            examinedCount: examinedCount,
            skippedSymbolicLinks: skippedSymbolicLinks,
            skippedPackages: skippedPackages,
            skippedUnreadableItems: skippedUnreadableItems,
            reachedLimit: reachedLimit
        )
    }

    /// Parses structured metadata from an Xcode `.xcarchive` bundle's `Info.plist`
    /// and checks whether `dSYMs/` contains `.dSYM` bundles. Rejects symlinked plists.
    public static func parseXcodeArchiveMetadata(at archiveURL: URL) -> XcodeArchiveEvidence {
        let fallbackName = archiveURL.deletingPathExtension().lastPathComponent
        let plistURL = archiveURL.appendingPathComponent("Info.plist", isDirectory: false)
        var plistDict: [String: Any]?
        var plistInfo = stat()
        if plistURL.path.withCString({ lstat($0, &plistInfo) }) == 0,
           (plistInfo.st_mode & S_IFMT) == S_IFREG,
           plistInfo.st_size <= 2 * 1_024 * 1_024,
           let data = try? Data(contentsOf: plistURL, options: [.mappedIfSafe]),
           let parsed = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
            plistDict = parsed
        }

        let appProps = plistDict?["ApplicationProperties"] as? [String: Any]
        let nameFromPlist = (plistDict?["Name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let schemeName = (plistDict?["SchemeName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let appPathName: String? = (appProps?["ApplicationPath"] as? String).map {
            URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent
        }
        let appName = [nameFromPlist, appPathName, schemeName, fallbackName]
            .compactMap { $0 }
            .first { !$0.isEmpty } ?? fallbackName

        let shortVersion = (appProps?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let buildVersion = (appProps?["CFBundleVersion"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let bundleIdentifier = (appProps?["CFBundleIdentifier"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let creationDate = (plistDict?["CreationDate"] as? Date)
            ?? (try? archiveURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)

        let dsymsURL = archiveURL.appendingPathComponent("dSYMs", isDirectory: true)
        var dsymsInfo = stat()
        let containsDSYMs: Bool
        if dsymsURL.path.withCString({ lstat($0, &dsymsInfo) }) == 0,
           (dsymsInfo.st_mode & S_IFMT) == S_IFDIR {
            containsDSYMs = FileTree.directChildren(of: dsymsURL).contains {
                $0.pathExtension.lowercased() == "dsym"
            }
        } else {
            containsDSYMs = false
        }

        return XcodeArchiveEvidence(
            appName: appName,
            bundleIdentifier: bundleIdentifier?.isEmpty == true ? nil : bundleIdentifier,
            shortVersion: shortVersion?.isEmpty == true ? nil : shortVersion,
            buildVersion: buildVersion?.isEmpty == true ? nil : buildVersion,
            schemeName: schemeName?.isEmpty == true ? nil : schemeName,
            creationDate: creationDate,
            containsDSYMs: containsDSYMs
        )
    }

    private static let compoundArchiveSuffixes = [
        ".tar.gz", ".tar.xz", ".tar.bz2", ".tar.zst", ".app.zip"
    ]

    public static func candidateDisplayName(for url: URL, isDirectory: Bool) -> String {
        let raw = url.lastPathComponent
        guard !isDirectory else { return raw }
        let lowered = raw.lowercased()
        for suffix in compoundArchiveSuffixes where lowered.hasSuffix(suffix) && raw.count > suffix.count {
            return String(raw.dropLast(suffix.count))
        }
        let stripped = url.deletingPathExtension().lastPathComponent
        return stripped.isEmpty ? raw : stripped
    }
}

public struct ProjectArtifactScanConfiguration: Codable, Equatable, Sendable {
    public static let defaultMinimumInactiveDays = 14
    public static let defaultDormantThresholdDays = 30
    public static let minimumDormantThresholdDays = 30
    public static let maximumDormantThresholdDays = 365
    public static let supportedInactiveDayOptions = [7, 14, 30, 60, 90]

    public let minimumInactiveDays: Int
    public let maximumDepth: Int
    public let maximumVisitedDirectories: Int
    public let maximumSourceEntriesPerProject: Int
    public let maximumArtifactEntries: Int
    public var dormantThresholdDays: Int {
        didSet {
            let clamped = Self.clampedDormantThresholdDays(dormantThresholdDays)
            if dormantThresholdDays != clamped {
                dormantThresholdDays = clamped
            }
        }
    }

    public static func clampedDormantThresholdDays(_ days: Int) -> Int {
        min(max(days, minimumDormantThresholdDays), maximumDormantThresholdDays)
    }

    public init(
        minimumInactiveDays: Int = Self.defaultMinimumInactiveDays,
        maximumDepth: Int = 5,
        maximumVisitedDirectories: Int = 4_000,
        maximumSourceEntriesPerProject: Int = 500,
        maximumArtifactEntries: Int = 250_000,
        dormantThresholdDays: Int = Self.defaultDormantThresholdDays
    ) {
        self.minimumInactiveDays = max(0, min(minimumInactiveDays, 365))
        self.maximumDepth = max(1, min(maximumDepth, 8))
        self.maximumVisitedDirectories = max(10, min(maximumVisitedDirectories, 20_000))
        self.maximumSourceEntriesPerProject = max(20, min(maximumSourceEntriesPerProject, 5_000))
        self.maximumArtifactEntries = max(1_000, min(maximumArtifactEntries, 500_000))
        self.dormantThresholdDays = Self.clampedDormantThresholdDays(dormantThresholdDays)
    }

    private enum CodingKeys: String, CodingKey {
        case minimumInactiveDays
        case maximumDepth
        case maximumVisitedDirectories
        case maximumSourceEntriesPerProject
        case maximumArtifactEntries
        case dormantThresholdDays
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            minimumInactiveDays: try container.decodeIfPresent(Int.self, forKey: .minimumInactiveDays) ?? Self.defaultMinimumInactiveDays,
            maximumDepth: try container.decodeIfPresent(Int.self, forKey: .maximumDepth) ?? 5,
            maximumVisitedDirectories: try container.decodeIfPresent(Int.self, forKey: .maximumVisitedDirectories) ?? 4_000,
            maximumSourceEntriesPerProject: try container.decodeIfPresent(Int.self, forKey: .maximumSourceEntriesPerProject) ?? 500,
            maximumArtifactEntries: try container.decodeIfPresent(Int.self, forKey: .maximumArtifactEntries) ?? 250_000,
            dormantThresholdDays: try container.decodeIfPresent(Int.self, forKey: .dormantThresholdDays) ?? Self.defaultDormantThresholdDays
        )
    }
}

public struct ProjectGitActivity: Hashable, Codable, Sendable {
    public enum State: String, Codable, Hashable, Sendable {
        case available
        case noCommits
        case unavailable
    }

    public let state: State
    public let lastCommitAt: Date?

    public init(state: State, lastCommitAt: Date? = nil) {
        self.state = state
        self.lastCommitAt = lastCommitAt
    }
}

public enum ProjectArtifactTierClassifier {
    public static func classify(
        now: Date,
        newestSourceModifiedAt: Date?,
        gitStatus: ProjectGitWorktreeStatus,
        activity: ProjectGitActivity?,
        dormantThresholdDays: Int
    ) -> (tier: ProjectArtifactActivityTier, reasons: [ProjectArtifactTierReason]) {
        let clampedDays = ProjectArtifactScanConfiguration.clampedDormantThresholdDays(dormantThresholdDays)
        let thresholdSeconds = TimeInterval(clampedDays) * 86_400

        // 1. Hot: any direct evidence of recent activity or uncommitted changes.
        var hotReasons: [ProjectArtifactTierReason] = []
        if let activity,
           activity.state == .available,
           let commitAt = activity.lastCommitAt,
           now.timeIntervalSince(commitAt) < thresholdSeconds {
            hotReasons.append(.recentCommit)
        }
        if let sourceAt = newestSourceModifiedAt,
           now.timeIntervalSince(sourceAt) < thresholdSeconds {
            hotReasons.append(.recentSourceChange)
        }
        if gitStatus == .dirty {
            hotReasons.append(.gitDirty)
        }
        if !hotReasons.isEmpty {
            return (.hot, hotReasons)
        }

        // 2. Dormant: every required cold fact directly verified and >= threshold.
        if gitStatus == .clean,
           let activity,
           activity.state == .available,
           let commitAt = activity.lastCommitAt,
           now.timeIntervalSince(commitAt) >= thresholdSeconds,
           let sourceAt = newestSourceModifiedAt,
           now.timeIntervalSince(sourceAt) >= thresholdSeconds {
            return (.dormant, [.commitOlderThanThreshold, .sourceOlderThanThreshold, .gitClean])
        }

        // 3. Unknown: fail closed whenever any required evidence is missing or unavailable.
        var unknownReasons: [ProjectArtifactTierReason] = []
        switch gitStatus {
        case .notGitRepository:
            unknownReasons.append(.notGitRepository)
        case .unavailable:
            unknownReasons.append(.gitUnavailable)
        case .clean, .dirty:
            break
        }

        if gitStatus != .notGitRepository {
            if let activity {
                switch activity.state {
                case .noCommits:
                    unknownReasons.append(.noCommits)
                case .unavailable:
                    if !unknownReasons.contains(.gitUnavailable) {
                        unknownReasons.append(.gitUnavailable)
                    }
                case .available:
                    if activity.lastCommitAt == nil, !unknownReasons.contains(.gitUnavailable) {
                        unknownReasons.append(.gitUnavailable)
                    }
                }
            } else if !unknownReasons.contains(.gitUnavailable) {
                unknownReasons.append(.gitUnavailable)
            }
        }

        if unknownReasons.isEmpty {
            if gitStatus == .clean {
                unknownReasons.append(.gitClean)
            }
            if let activity,
               activity.state == .available,
               let commitAt = activity.lastCommitAt,
               now.timeIntervalSince(commitAt) >= thresholdSeconds {
                unknownReasons.append(.commitOlderThanThreshold)
            }
            if unknownReasons.isEmpty {
                unknownReasons.append(.gitUnavailable)
            }
        }

        return (.unknown, unknownReasons)
    }
}

/// Opt-in scanner for manifest-anchored stale project and agent-worktree build
/// artifact directories. Never traverses Home unsolicited; only scans explicit
/// user-authorized workspace roots with strict depth/entry bounds, read-only
/// git status badging, symlink rejection, and active open-file filtering.
public struct ProjectArtifactScanner: Sendable {
    public typealias OpenFileProbe = @Sendable () async -> AgentWorkspaceOpenFileProbe.Result
    public typealias GitStatusProbe = @Sendable (URL) async -> ProjectGitWorktreeStatus
    public typealias GitActivityProbe = @Sendable (URL) async -> ProjectGitActivity

    private static let skippedTraversalDirectoryNames: Set<String> = [
        ".git", ".hg", ".svn", ".Trash", ".Spotlight-V100",
        ".fseventsd", ".TemporaryItems", ".DocumentRevisions-V100"
    ]

    public let homeDirectory: URL
    public let workspaceRoots: [URL]
    public let configuration: ProjectArtifactScanConfiguration
    private let openFileProbe: OpenFileProbe
    private let gitStatusProbe: GitStatusProbe
    private let gitActivityProbe: GitActivityProbe

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        workspaceRoots: [URL],
        configuration: ProjectArtifactScanConfiguration = ProjectArtifactScanConfiguration(),
        openFileProbe: @escaping OpenFileProbe = { await AgentWorkspaceOpenFileProbe().capture() },
        gitStatusProbe: @escaping GitStatusProbe = { await ProjectArtifactScanner.defaultReadOnlyGitStatusProbe($0) },
        gitActivityProbe: @escaping GitActivityProbe = { await ProjectArtifactScanner.defaultReadOnlyGitActivityProbe($0) }
    ) {
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.workspaceRoots = workspaceRoots.map(\.standardizedFileURL)
        self.configuration = configuration
        self.openFileProbe = openFileProbe
        self.gitStatusProbe = gitStatusProbe
        self.gitActivityProbe = gitActivityProbe
    }

    public func scanWithEvidence(now: Date = Date()) async -> CleanupRuleScanResult {
        guard !workspaceRoots.isEmpty else {
            return CleanupRuleScanResult(
                candidates: [],
                insights: .empty,
                roots: [],
                issues: [],
                protectedHotArtifacts: []
            )
        }

        let homeDirectory = self.homeDirectory
        let requestedRoots = self.workspaceRoots
        let configuration = self.configuration
        let openFileProbe = self.openFileProbe
        let gitStatusProbe = self.gitStatusProbe
        let gitActivityProbe = self.gitActivityProbe

        let worker = Task.detached(priority: .userInitiated) {
            var seenRootPaths = Set<String>()
            let uniqueRoots = requestedRoots.filter {
                seenRootPaths.insert($0.standardizedFileURL.path).inserted
            }

            var rootEvidences: [CleanupScanRootEvidence] = []
            var validRoots: [URL] = []
            var skippedUnsafeRoots = 0
            var skippedSymbolicLinks = 0
            var skippedPackages = 0
            var skippedUnreadableItems = 0
            var skippedDepthLimits = 0
            var reachedFileLimit = false
            var examinedDirectoryCount = 0
            var issues: [CleanupScanIssue] = []

            func recordIssue(_ url: URL, _ reason: CleanupScanSkipReason) {
                guard issues.count < CleanupScanIssue.maximumPerScanner else { return }
                issues.append(CleanupScanIssue(url: url, reason: reason))
            }

            for root in uniqueRoots {
                let displayName = root.lastPathComponent.isEmpty ? root.path : root.lastPathComponent
                let pathHint = Self.redactedPath(root, homeDirectory: homeDirectory)
                let rawStatus = CleanupScanRootInspector.status(of: root)
                if rawStatus == .missing {
                    rootEvidences.append(CleanupScanRootEvidence(name: displayName, pathHint: pathHint, status: .missing))
                    continue
                }
                if rawStatus == .unreadable {
                    rootEvidences.append(CleanupScanRootEvidence(name: displayName, pathHint: pathHint, status: .unreadable))
                    skippedUnreadableItems += 1
                    recordIssue(root, .unreadable)
                    continue
                }
                guard rawStatus == .checked,
                      SafePathPolicy.isAllowedWorkspaceRoot(root, homeDirectory: homeDirectory) else {
                    rootEvidences.append(CleanupScanRootEvidence(name: displayName, pathHint: pathHint, status: .unsafe))
                    skippedUnsafeRoots += 1
                    recordIssue(root, .unsafeRoot)
                    continue
                }
                rootEvidences.append(CleanupScanRootEvidence(name: displayName, pathHint: pathHint, status: .checked))
                validRoots.append(root)
            }

            guard !validRoots.isEmpty else {
                return CleanupRuleScanResult(
                    candidates: [],
                    insights: CleanupScanInsights(
                        examinedFileCount: examinedDirectoryCount,
                        skippedSymbolicLinkCount: skippedSymbolicLinks,
                        skippedPackageCount: skippedPackages,
                        skippedUnreadableItemCount: skippedUnreadableItems,
                        skippedDepthLimitCount: skippedDepthLimits,
                        skippedUnsafeRootCount: skippedUnsafeRoots,
                        reachedFileLimit: reachedFileLimit
                    ),
                    roots: rootEvidences,
                    issues: issues
                )
            }

            let openFileSnapshot = await openFileProbe()
            let activityIndex = openFileSnapshot.succeeded
                ? CleanupActivityPreflight.Index(snapshot: openFileSnapshot)
                : nil

            let day: TimeInterval = 86_400
            let policy = SafePathPolicy(
                homeDirectory: homeDirectory,
                optedInWorkspaceRoots: validRoots
            )
            var candidates: [CleanupCandidate] = []
            var protectedHotArtifacts: [ProjectArtifactHotNotice] = []
            var gitStatusCache: [String: ProjectGitWorktreeStatus] = [:]
            var gitActivityCache: [String: ProjectGitActivity] = [:]
            var visitedDirectoriesTotal = 0

            rootLoop: for workspaceRoot in validRoots {
                guard !Task.isCancelled else { break rootLoop }
                var queue: [(url: URL, depth: Int)] = [(workspaceRoot, 0)]
                var cursor = 0

                while cursor < queue.count {
                    guard !Task.isCancelled else { break rootLoop }
                    if visitedDirectoriesTotal >= configuration.maximumVisitedDirectories {
                        reachedFileLimit = true
                        recordIssue(workspaceRoot, .fileLimit)
                        break rootLoop
                    }

                    let current = queue[cursor]
                    cursor += 1
                    visitedDirectoriesTotal += 1
                    examinedDirectoryCount += 1

                    let childrenResult = FileTree.directChildrenResult(of: current.url, includingHidden: true)
                    if childrenResult.readErrorCount > 0 {
                        skippedUnreadableItems += childrenResult.readErrorCount
                        recordIssue(current.url, .unreadable)
                    }

                    var regularFiles = Set<String>()
                    var subdirectories: [(name: String, url: URL)] = []

                    for child in childrenResult.children {
                        var info = stat()
                        guard child.path.withCString({ lstat($0, &info) }) == 0 else {
                            skippedUnreadableItems += 1
                            recordIssue(child, .unreadable)
                            continue
                        }
                        let fileType = info.st_mode & S_IFMT
                        if fileType == S_IFLNK {
                            skippedSymbolicLinks += 1
                            recordIssue(child, .symbolicLink)
                            continue
                        }
                        if fileType == S_IFREG {
                            regularFiles.insert(child.lastPathComponent)
                            continue
                        }
                        guard fileType == S_IFDIR else { continue }
                        if (try? child.resourceValues(forKeys: [.isPackageKey]).isPackage) == true {
                            skippedPackages += 1
                            recordIssue(child, .packageBoundary)
                            continue
                        }
                        subdirectories.append((child.lastPathComponent, child))
                    }

                    let subdirByName = Dictionary(
                        subdirectories.map { ($0.name, $0.url) },
                        uniquingKeysWith: { first, _ in first }
                    )

                    var matchedRules: [(rule: ProjectArtifactManifestRule, artifactURL: URL, manifestFilename: String)] = []
                    for rule in ProjectArtifactManifestRule.allRules {
                        guard let artifactURL = subdirByName[rule.artifactDirectoryName],
                              let manifestFilename = rule.manifestRequirement.matchingFilename(in: regularFiles) else {
                            continue
                        }
                        matchedRules.append((rule, artifactURL, manifestFilename))
                    }

                    if !matchedRules.isEmpty {
                        let newestSourceDate = Self.newestSourceModificationDate(
                            in: current.url,
                            maximumEntries: configuration.maximumSourceEntriesPerProject
                        )
                        if let newestSourceDate {
                            let elapsed = now.timeIntervalSince(newestSourceDate)
                            let meetsCandidateInactivityThreshold = elapsed >= Double(configuration.minimumInactiveDays) * day
                            let gitInfo = Self.locateGitRepository(
                                for: current.url,
                                boundedBy: workspaceRoot
                            )
                            let gitStatus: ProjectGitWorktreeStatus
                            let gitActivity: ProjectGitActivity?
                            if let repoRoot = gitInfo.repoRoot {
                                if let cachedStatus = gitStatusCache[repoRoot.path] {
                                    gitStatus = cachedStatus
                                } else {
                                    let probed = await gitStatusProbe(repoRoot)
                                    gitStatusCache[repoRoot.path] = probed
                                    gitStatus = probed
                                }
                                if let cachedActivity = gitActivityCache[repoRoot.path] {
                                    gitActivity = cachedActivity
                                } else {
                                    let probedActivity = await gitActivityProbe(repoRoot)
                                    gitActivityCache[repoRoot.path] = probedActivity
                                    gitActivity = probedActivity
                                }
                            } else {
                                gitStatus = .notGitRepository
                                gitActivity = nil
                            }

                            let classification = ProjectArtifactTierClassifier.classify(
                                now: now,
                                newestSourceModifiedAt: newestSourceDate,
                                gitStatus: gitStatus,
                                activity: gitActivity,
                                dormantThresholdDays: configuration.dormantThresholdDays
                            )

                            let projectName = current.url.lastPathComponent.isEmpty
                                ? current.url.path
                                : current.url.lastPathComponent

                            if meetsCandidateInactivityThreshold {
                                let inactiveDays = max(0, Int(elapsed / day))
                                for match in matchedRules {
                                    guard !Task.isCancelled else { break rootLoop }
                                    guard (try? policy.validateWorkspaceArtifactTarget(match.artifactURL)) != nil else {
                                        continue
                                    }
                                    if let activityIndex {
                                        let canonicalArtifact = match.artifactURL.resolvingSymlinksInPath().standardizedFileURL
                                        if (try? activityIndex.validate(target: match.artifactURL)) == nil
                                            || (try? activityIndex.validate(target: canonicalArtifact)) == nil {
                                            continue
                                        }
                                    }
                                    let metrics = FileTree.metrics(
                                        of: match.artifactURL,
                                        skipPackages: false,
                                        includeLatestModificationDate: false,
                                        maximumEntries: configuration.maximumArtifactEntries,
                                        stayOnFileSystem: true
                                    )
                                    guard metrics.allocatedBytes > 0,
                                          let identity = try? CleanupFileIdentity.captureDirectory(at: match.artifactURL) else {
                                        continue
                                    }
                                    let evidence = ProjectArtifactEvidence(
                                        workspaceRoot: workspaceRoot,
                                        projectRoot: current.url,
                                        projectName: projectName,
                                        ecosystem: match.rule.ecosystem,
                                        manifestFilename: match.manifestFilename,
                                        artifactDirectoryName: match.rule.artifactDirectoryName,
                                        newestSourceModifiedAt: newestSourceDate,
                                        inactiveDays: inactiveDays,
                                        gitStatus: gitStatus,
                                        isGitWorktree: gitInfo.isWorktree,
                                        lastCommitAt: gitActivity?.lastCommitAt,
                                        activityTier: classification.tier,
                                        tierReasons: classification.reasons
                                    )
                                    var detailParts = [
                                        CoreText.format("%@ 构建产物（匹配 %@）", "\(match.rule.ecosystem.rawValue)", "\(match.manifestFilename)"),
                                        CoreText.format("源码 %@ 天未变动", "\(inactiveDays)")
                                    ]
                                    if gitInfo.isWorktree {
                                        detailParts.append("Git Worktree")
                                    }
                                    if gitStatus == .dirty {
                                        detailParts.append("Git 有未提交更改")
                                    }
                                    candidates.append(
                                        CleanupCandidate(
                                            name: "\(projectName) · \(match.rule.artifactDirectoryName)",
                                            url: match.artifactURL,
                                            kind: .projectArtifact,
                                            allocatedBytes: metrics.allocatedBytes,
                                            modifiedAt: newestSourceDate,
                                            isRecommended: false,
                                            detail: detailParts.joined(separator: " · "),
                                            fileIdentity: identity,
                                            projectArtifactEvidence: evidence
                                        )
                                    )
                                }
                            } else if classification.tier == .hot {
                                // Below `minimumInactiveDays` and verified `.hot`: emit read-only hot
                                // protection notices, NEVER a `CleanupCandidate`. Cold (`.dormant`) or
                                // `.unknown` projects below `minimumInactiveDays` are omitted from both
                                // `candidates` and `protectedHotArtifacts`.
                                let noticeReasons = classification.reasons.isEmpty
                                    ? [ProjectArtifactTierReason.recentSourceChange]
                                    : classification.reasons
                                for match in matchedRules {
                                    guard !Task.isCancelled else { break rootLoop }
                                    guard (try? policy.validateWorkspaceArtifactTarget(match.artifactURL)) != nil else {
                                        continue
                                    }
                                    if let activityIndex {
                                        let canonicalArtifact = match.artifactURL.resolvingSymlinksInPath().standardizedFileURL
                                        if (try? activityIndex.validate(target: match.artifactURL)) == nil
                                            || (try? activityIndex.validate(target: canonicalArtifact)) == nil {
                                            continue
                                        }
                                    }
                                    let metrics = FileTree.metrics(
                                        of: match.artifactURL,
                                        skipPackages: false,
                                        includeLatestModificationDate: false,
                                        maximumEntries: configuration.maximumArtifactEntries,
                                        stayOnFileSystem: true
                                    )
                                    guard metrics.allocatedBytes > 0 else {
                                        continue
                                    }
                                    protectedHotArtifacts.append(
                                        ProjectArtifactHotNotice(
                                            id: match.artifactURL.standardizedFileURL.path,
                                            projectName: projectName,
                                            artifactDirectoryName: match.rule.artifactDirectoryName,
                                            allocatedBytes: metrics.allocatedBytes,
                                            reasons: noticeReasons,
                                            lastCommitAt: gitActivity?.lastCommitAt
                                        )
                                    )
                                }
                            }
                        }
                    }

                    // Descend into non-artifact, non-VCS subdirectories within depth budget.
                    let nextDepth = current.depth + 1
                    for sub in subdirectories {
                        if Self.skippedTraversalDirectoryNames.contains(sub.name)
                            || ProjectArtifactManifestRule.artifactDirectoryNames.contains(sub.name) {
                            continue
                        }
                        if nextDepth > configuration.maximumDepth {
                            skippedDepthLimits += 1
                            recordIssue(sub.url, .depthLimit)
                            continue
                        }
                        queue.append((sub.url, nextDepth))
                    }
                }
            }

            var seenPaths = Set<String>()
            let uniqueCandidates = candidates.filter {
                seenPaths.insert($0.url.standardizedFileURL.path).inserted
            }
            let sorted = uniqueCandidates.sorted {
                if $0.allocatedBytes != $1.allocatedBytes {
                    return $0.allocatedBytes > $1.allocatedBytes
                }
                return $0.url.path < $1.url.path
            }

            var seenHotPaths = Set<String>()
            let uniqueHotNotices = protectedHotArtifacts.filter {
                seenHotPaths.insert($0.id).inserted
            }
            let sortedHotNotices = uniqueHotNotices.sorted {
                if $0.allocatedBytes != $1.allocatedBytes {
                    return $0.allocatedBytes > $1.allocatedBytes
                }
                return $0.id < $1.id
            }

            return CleanupRuleScanResult(
                candidates: sorted,
                insights: CleanupScanInsights(
                    examinedFileCount: examinedDirectoryCount,
                    skippedSymbolicLinkCount: skippedSymbolicLinks,
                    skippedPackageCount: skippedPackages,
                    skippedUnreadableItemCount: skippedUnreadableItems,
                    skippedDepthLimitCount: skippedDepthLimits,
                    skippedUnsafeRootCount: skippedUnsafeRoots,
                    reachedFileLimit: reachedFileLimit
                ),
                roots: rootEvidences,
                issues: issues,
                protectedHotArtifacts: sortedHotNotices
            )
        }

        return await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    /// Computes project staleness from the newest regular source/config file
    /// inside `projectRoot`, skipping VCS internals, build-artifact directories,
    /// symlinks, packages, and `.DS_Store`.
    static func newestSourceModificationDate(
        in projectRoot: URL,
        maximumEntries: Int = 500,
        maximumDepth: Int = 4
    ) -> Date? {
        var latest: Date?
        var queue: [(url: URL, depth: Int)] = [(projectRoot, 0)]
        var cursor = 0
        var visited = 0

        while cursor < queue.count && visited < maximumEntries {
            let current = queue[cursor]
            cursor += 1
            let children = FileTree.directChildren(of: current.url, includingHidden: true)
            for child in children {
                if visited >= maximumEntries { break }
                let name = child.lastPathComponent
                if name == ".DS_Store" { continue }
                var info = stat()
                guard child.path.withCString({ lstat($0, &info) }) == 0 else { continue }
                let fileType = info.st_mode & S_IFMT
                if fileType == S_IFLNK { continue }
                visited += 1
                if fileType == S_IFREG {
                    let modified = Date(
                        timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)
                            + TimeInterval(info.st_mtimespec.tv_nsec) / 1_000_000_000
                    )
                    latest = latest.map { max($0, modified) } ?? modified
                } else if fileType == S_IFDIR {
                    if Self.skippedTraversalDirectoryNames.contains(name)
                        || ProjectArtifactManifestRule.artifactDirectoryNames.contains(name) {
                        continue
                    }
                    if current.depth < maximumDepth {
                        queue.append((child, current.depth + 1))
                    }
                }
            }
        }
        return latest
    }

    private static func isPath(_ path: String, withinCanonicalBound canonicalBound: String) -> Bool {
        if canonicalBound == "/" {
            return path.hasPrefix("/")
        }
        return path == canonicalBound || path.hasPrefix(canonicalBound + "/")
    }

    public static func locateGitRepository(
        for projectRoot: URL,
        boundedBy workspaceRoot: URL
    ) -> (repoRoot: URL?, isWorktree: Bool) {
        let rawBound = workspaceRoot.resolvingSymlinksInPath().standardizedFileURL.path
        let canonicalBound = rawBound.count > 1 && rawBound.hasSuffix("/")
            ? String(rawBound.dropLast())
            : rawBound
        var current = projectRoot.resolvingSymlinksInPath().standardizedFileURL
        guard isPath(current.path, withinCanonicalBound: canonicalBound) else {
            return (nil, false)
        }

        while true {
            let gitEntry = current.appendingPathComponent(".git")
            var info = stat()
            if gitEntry.path.withCString({ lstat($0, &info) }) == 0 {
                let fileType = info.st_mode & S_IFMT
                if fileType == S_IFREG {
                    return (current, true)
                }
                if fileType == S_IFDIR {
                    return (current, false)
                }
            }
            if current.path == canonicalBound || current.path == "/" {
                break
            }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path || !isPath(parent.path, withinCanonicalBound: canonicalBound) {
                break
            }
            current = parent
        }
        return (nil, false)
    }

    public static let gitExecutablePath = "/usr/bin/git"
    public static let readOnlyGitTimeout: TimeInterval = 2.0
    public static let readOnlyGitStatusMaximumStdoutBytes = 262_144
    public static let readOnlyGitActivityMaximumStdoutBytes = 65_536
    public static let hardenedReadOnlyGitArgumentsPrefix: [String] = [
        "-c", "core.fsmonitor=false",
        "-c", "core.hooksPath=/dev/null",
        "--no-optional-locks"
    ]

    private static func containsControlCharacterOrNul(_ path: String) -> Bool {
        path.unicodeScalars.contains { scalar in
            scalar.value == 0 || CharacterSet.controlCharacters.contains(scalar)
        }
    }

    internal static func validatedReadOnlyGitRepositoryPath(_ repoRoot: URL) -> String? {
        guard repoRoot.isFileURL else {
            return nil
        }
        let rawPath = repoRoot.path
        guard rawPath.hasPrefix("/"),
              !containsControlCharacterOrNul(rawPath) else {
            return nil
        }
        let standardized = repoRoot.standardizedFileURL
        let standardizedPath = standardized.path
        guard standardizedPath.hasPrefix("/"),
              !containsControlCharacterOrNul(standardizedPath) else {
            return nil
        }
        guard !PrivacyPathDenylist.isDenied(repoRoot),
              !PrivacyPathDenylist.isDenied(standardized) else {
            return nil
        }
        var info = stat()
        guard standardizedPath.withCString({ Darwin.lstat($0, &info) }) == 0,
              (info.st_mode & S_IFMT) == S_IFDIR else {
            return nil
        }
        return standardizedPath
    }

    public static func defaultReadOnlyGitStatusProbe(_ repoRoot: URL) async -> ProjectGitWorktreeStatus {
        guard let repoPath = validatedReadOnlyGitRepositoryPath(repoRoot) else {
            return .unavailable
        }
        let arguments = hardenedReadOnlyGitArgumentsPrefix + [
            "-C", repoPath,
            "status", "--porcelain=v1", "--untracked-files=normal"
        ]
        let outcome = await ReadOnlyGitSubprocess.run(
            executablePath: gitExecutablePath,
            arguments: arguments,
            timeout: readOnlyGitTimeout,
            maximumStdoutBytes: readOnlyGitStatusMaximumStdoutBytes
        )
        guard case .succeeded(let stdout, _) = outcome else {
            return .unavailable
        }
        let text = String(decoding: stdout, as: UTF8.self)
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? .clean
            : .dirty
    }

    public static func defaultReadOnlyGitActivityProbe(_ repoRoot: URL) async -> ProjectGitActivity {
        guard let repoPath = validatedReadOnlyGitRepositoryPath(repoRoot) else {
            return ProjectGitActivity(state: .unavailable, lastCommitAt: nil)
        }
        let arguments = hardenedReadOnlyGitArgumentsPrefix + [
            "-C", repoPath,
            "log", "-1", "--all", "--format=%ct"
        ]
        let outcome = await ReadOnlyGitSubprocess.run(
            executablePath: gitExecutablePath,
            arguments: arguments,
            timeout: readOnlyGitTimeout,
            maximumStdoutBytes: readOnlyGitActivityMaximumStdoutBytes
        )
        return parseGitActivityOutcome(outcome)
    }

    internal static func parseGitActivityOutcome(_ outcome: ReadOnlyGitSubprocess.Outcome) -> ProjectGitActivity {
        switch outcome {
        case let .succeeded(stdout, _):
            let trimmed = String(decoding: stdout, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return ProjectGitActivity(state: .noCommits, lastCommitAt: nil)
            }
            guard let seconds = Int64(trimmed) else {
                return ProjectGitActivity(state: .unavailable, lastCommitAt: nil)
            }
            let interval = TimeInterval(seconds)
            guard interval.isFinite else {
                return ProjectGitActivity(state: .unavailable, lastCommitAt: nil)
            }
            return ProjectGitActivity(
                state: .available,
                lastCommitAt: Date(timeIntervalSince1970: interval)
            )
        case let .nonZeroExit(code, _, stderr):
            if code == 128 {
                let stderrText = String(decoding: stderr, as: UTF8.self).lowercased()
                if stderrText.contains("does not have any commits yet") {
                    return ProjectGitActivity(state: .noCommits, lastCommitAt: nil)
                }
            }
            return ProjectGitActivity(state: .unavailable, lastCommitAt: nil)
        case .signaled, .timedOut, .cancelled, .exceededOutputLimit, .unavailable, .readError:
            return ProjectGitActivity(state: .unavailable, lastCommitAt: nil)
        }
    }

    private static func redactedPath(_ url: URL, homeDirectory: URL) -> String {
        let path = url.standardizedFileURL.path
        let home = homeDirectory.standardizedFileURL.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") {
            return "~" + String(path.dropFirst(home.count))
        }
        return path
    }
}

/// Hardened, bounded `posix_spawn` runner dedicated to read-only Git probes.
/// Mirrors `LaunchAgentDeepAuditor`'s audited subprocess pattern:
/// - Fixed executable path (no `PATH` lookup)
/// - `POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETPGROUP`
/// - Minimal read-only, non-interactive environment (`GIT_TERMINAL_PROMPT=0`, `GIT_OPTIONAL_LOCKS=0`)
/// - Non-blocking dual-pipe (`poll`) bounded stdout/stderr collection
/// - Single-lock serialized `waitpid` + `Darwin.kill` guarded by `proc_pidinfo` start-time & PPID identity
internal enum ReadOnlyGitSubprocess {
    private static let maximumStderrBytes = 16_384
    private static let maximumStderrDrainBytes = 262_144
    private static let identityMissingReapBoundMilliseconds: UInt64 = 250
    private static let terminatedReapBoundMilliseconds: UInt64 = 500
    private static let normalExitReapBoundMilliseconds: UInt64 = 500

    private static func relocateFDAboveStdioIfNeeded(_ fd: Int32) -> Int32? {
        guard fd >= 0 else { return nil }
        if fd <= STDERR_FILENO {
            let relocated = Darwin.fcntl(fd, F_DUPFD_CLOEXEC, STDERR_FILENO + 1)
            Darwin.close(fd)
            return relocated >= 0 ? relocated : nil
        }
        _ = Darwin.fcntl(fd, F_SETFD, FD_CLOEXEC)
        return fd
    }

    private struct ChildProcessIdentity: Equatable, Sendable {
        let pid: pid_t
        let startSeconds: UInt64
        let startMicroseconds: UInt64
        let parentPID: pid_t
    }

    private struct State: Sendable {
        var pid: pid_t?
        var identity: ChildProcessIdentity?
        var reaped: Bool = false
        var exitStatus: Int32 = 0
        var timedOut: Bool = false
        var cancelled: Bool = false
        var exceededOutputLimit: Bool = false
        var terminationRequested: Bool = false
    }

    internal enum Outcome: Equatable, Sendable {
        case succeeded(stdout: Data, stderr: Data)
        case nonZeroExit(code: Int32, stdout: Data, stderr: Data)
        case signaled(Int32)
        case timedOut
        case cancelled
        case exceededOutputLimit
        case unavailable
        case readError
    }

    private enum PipeReadOutcome {
        case ok(stdout: Data, stderr: Data)
        case aborted
        case exceededLimit
        case readError
    }

    private static func childProcessIdentity(of pid: pid_t) -> ChildProcessIdentity? {
        guard pid > 0 else { return nil }
        var info = proc_bsdinfo()
        let expectedSize = Int32(MemoryLayout<proc_bsdinfo>.size)
        let copied = withUnsafeMutablePointer(to: &info) { pointer in
            proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, pointer, expectedSize)
        }
        guard copied == expectedSize, info.pbi_pid == UInt32(pid) else {
            return nil
        }
        return ChildProcessIdentity(
            pid: pid,
            startSeconds: info.pbi_start_tvsec,
            startMicroseconds: info.pbi_start_tvusec,
            parentPID: pid_t(info.pbi_ppid)
        )
    }

    private static func reapIfExitedLocked(_ state: inout State) -> Bool {
        if state.reaped { return true }
        guard let pid = state.pid, pid > 0 else { return true }
        while true {
            var status: Int32 = 0
            let result = Darwin.waitpid(pid, &status, WNOHANG)
            if result == pid {
                state.reaped = true
                state.exitStatus = status
                return true
            }
            if result == 0 { return false }
            if errno == EINTR { continue }
            if errno == ECHILD {
                state.reaped = true
                return true
            }
            return false
        }
    }

    private static func sendSignalLocked(_ signalNumber: Int32, state: inout State) -> Bool {
        if reapIfExitedLocked(&state) { return false }
        guard let pid = state.pid,
              pid > 0,
              let expectedIdentity = state.identity,
              let currentIdentity = childProcessIdentity(of: pid),
              currentIdentity == expectedIdentity,
              currentIdentity.parentPID == Darwin.getpid() else {
            return false
        }
        _ = Darwin.kill(-pid, signalNumber)
        _ = Darwin.kill(pid, signalNumber)
        return true
    }

    private static func terminateProcessSafely(stateLock: OSAllocatedUnfairLock<State>) {
        let shouldEscalate: Bool = stateLock.withLock { state in
            guard !state.reaped, state.pid != nil else { return false }
            let isFirst = !state.terminationRequested
            state.terminationRequested = true
            _ = sendSignalLocked(SIGTERM, state: &state)
            return isFirst && !state.reaped
        }
        guard shouldEscalate else { return }
        Task.detached(priority: .utility) {
            try? await Task.sleep(for: .milliseconds(100))
            stateLock.withLock { state in
                _ = sendSignalLocked(SIGKILL, state: &state)
            }
        }
    }

    @discardableResult
    private static func waitForChildReap(
        stateLock: OSAllocatedUnfairLock<State>,
        maximumWaitMilliseconds: UInt64?
    ) -> Bool {
        let initialCheck = stateLock.withLock { state -> (reaped: Bool, hasIdentity: Bool) in
            (reapIfExitedLocked(&state), state.identity != nil)
        }
        if initialCheck.reaped {
            return true
        }

        // If `proc_pidinfo` could not capture child identity, bound the WNOHANG
        // poll strictly so `waitForChildReap` can never block indefinitely.
        let effectiveBoundMs: UInt64?
        if !initialCheck.hasIdentity {
            if let maximumWaitMilliseconds {
                effectiveBoundMs = min(maximumWaitMilliseconds, identityMissingReapBoundMilliseconds)
            } else {
                effectiveBoundMs = identityMissingReapBoundMilliseconds
            }
        } else {
            effectiveBoundMs = maximumWaitMilliseconds
        }

        let deadlineNanos: UInt64? = effectiveBoundMs.map { ms in
            DispatchTime.now().uptimeNanoseconds &+ (ms * 1_000_000)
        }

        var pollMicroseconds: useconds_t = 1_000
        while true {
            let reaped = stateLock.withLock { state in
                reapIfExitedLocked(&state)
            }
            if reaped { return true }
            if let deadlineNanos, DispatchTime.now().uptimeNanoseconds >= deadlineNanos {
                return stateLock.withLock { state in
                    reapIfExitedLocked(&state)
                }
            }
            Darwin.usleep(pollMicroseconds)
            if pollMicroseconds < 10_000 {
                pollMicroseconds = min(10_000, pollMicroseconds * 2)
            }
        }
    }

    private static func setNonBlocking(_ fd: Int32) {
        let flags = Darwin.fcntl(fd, F_GETFL)
        if flags >= 0 {
            _ = Darwin.fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }
    }

    private static func drainNonBlockingOnce(
        fd: Int32,
        isStdout: Bool,
        isOpen: inout Bool,
        stdoutData: inout Data,
        stderrData: inout Data,
        stderrTotalBytes: inout Int,
        maximumStdoutBytes: Int,
        chunk: inout [UInt8]
    ) -> PipeReadOutcome? {
        guard isOpen else { return nil }
        while true {
            let bytesRead: ssize_t = chunk.withUnsafeMutableBytes { rawBuf in
                guard let base = rawBuf.baseAddress else { return -1 }
                return Darwin.read(fd, base, rawBuf.count)
            }
            if bytesRead > 0 {
                let count = Int(bytesRead)
                if isStdout {
                    if stdoutData.count + count > maximumStdoutBytes {
                        return .exceededLimit
                    }
                    stdoutData.append(contentsOf: chunk[0..<count])
                } else {
                    stderrTotalBytes += count
                    if stderrTotalBytes > maximumStderrDrainBytes {
                        return .exceededLimit
                    }
                    let remainingCap = maximumStderrBytes - stderrData.count
                    if remainingCap > 0 {
                        stderrData.append(contentsOf: chunk[0..<min(count, remainingCap)])
                    }
                }
            } else if bytesRead == 0 {
                isOpen = false
                return nil
            } else {
                let err = errno
                if err == EINTR { continue }
                if err == EAGAIN || err == EWOULDBLOCK { return nil }
                return .readError
            }
        }
    }

    private static func readBoundedPipes(
        stdoutFD: Int32,
        stderrFD: Int32,
        maximumStdoutBytes: Int,
        stateLock: OSAllocatedUnfairLock<State>
    ) -> PipeReadOutcome {
        setNonBlocking(stdoutFD)
        setNonBlocking(stderrFD)

        var stdoutData = Data()
        stdoutData.reserveCapacity(min(maximumStdoutBytes, 16_384))
        var stderrData = Data()
        var stderrTotalBytes = 0

        var stdoutOpen = true
        var stderrOpen = true
        let chunkSize = 8_192
        var chunk = [UInt8](repeating: 0, count: chunkSize)

        func abortIfTimedOutOrCancelled() -> PipeReadOutcome? {
            let aborted = stateLock.withLock { $0.timedOut || $0.cancelled }
            guard aborted else { return nil }
            // At most one non-blocking drain pass before breaking out and closing
            // the pipe read ends so detached grandchildren cannot stall this task.
            _ = drainNonBlockingOnce(
                fd: stdoutFD,
                isStdout: true,
                isOpen: &stdoutOpen,
                stdoutData: &stdoutData,
                stderrData: &stderrData,
                stderrTotalBytes: &stderrTotalBytes,
                maximumStdoutBytes: maximumStdoutBytes,
                chunk: &chunk
            )
            _ = drainNonBlockingOnce(
                fd: stderrFD,
                isStdout: false,
                isOpen: &stderrOpen,
                stdoutData: &stdoutData,
                stderrData: &stderrData,
                stderrTotalBytes: &stderrTotalBytes,
                maximumStdoutBytes: maximumStdoutBytes,
                chunk: &chunk
            )
            return .aborted
        }

        while stdoutOpen || stderrOpen {
            if let aborted = abortIfTimedOutOrCancelled() {
                return aborted
            }

            var pollFDs: [pollfd] = []
            var pollIsStdout: [Bool] = []
            if stdoutOpen {
                pollFDs.append(pollfd(fd: stdoutFD, events: Int16(POLLIN), revents: 0))
                pollIsStdout.append(true)
            }
            if stderrOpen {
                pollFDs.append(pollfd(fd: stderrFD, events: Int16(POLLIN), revents: 0))
                pollIsStdout.append(false)
            }

            let ready = pollFDs.withUnsafeMutableBufferPointer { buf -> Int32 in
                guard let base = buf.baseAddress else { return -1 }
                return Darwin.poll(base, nfds_t(buf.count), 50)
            }
            if ready < 0 {
                if errno == EINTR { continue }
                return .readError
            }
            if ready == 0 {
                if let aborted = abortIfTimedOutOrCancelled() {
                    return aborted
                }
                continue
            }

            for index in pollFDs.indices {
                let revents = pollFDs[index].revents
                if revents == 0 { continue }
                let fd = pollFDs[index].fd
                let isStdout = pollIsStdout[index]
                let outcome: PipeReadOutcome?
                if isStdout {
                    outcome = drainNonBlockingOnce(
                        fd: fd,
                        isStdout: true,
                        isOpen: &stdoutOpen,
                        stdoutData: &stdoutData,
                        stderrData: &stderrData,
                        stderrTotalBytes: &stderrTotalBytes,
                        maximumStdoutBytes: maximumStdoutBytes,
                        chunk: &chunk
                    )
                } else {
                    outcome = drainNonBlockingOnce(
                        fd: fd,
                        isStdout: false,
                        isOpen: &stderrOpen,
                        stdoutData: &stdoutData,
                        stderrData: &stderrData,
                        stderrTotalBytes: &stderrTotalBytes,
                        maximumStdoutBytes: maximumStdoutBytes,
                        chunk: &chunk
                    )
                }
                if let outcome {
                    return outcome
                }
            }
        }

        return .ok(stdout: stdoutData, stderr: stderrData)
    }

    internal static func run(
        executablePath: String,
        arguments: [String],
        timeout: TimeInterval,
        maximumStdoutBytes: Int
    ) async -> Outcome {
        if Task.isCancelled { return .cancelled }
        guard timeout > 0 else { return .timedOut }
        guard maximumStdoutBytes >= 0 else { return .exceededOutputLimit }
        guard FileManager.default.isExecutableFile(atPath: executablePath) else {
            return .unavailable
        }

        let stateLock = OSAllocatedUnfairLock(initialState: State())

        let worker = Task.detached(priority: .utility) { () -> Outcome in
            let abortedBeforeSpawn: Outcome? = stateLock.withLock { state in
                if state.cancelled { return .cancelled }
                if state.timedOut { return .timedOut }
                return nil
            }
            if let abortedBeforeSpawn { return abortedBeforeSpawn }

            var stdoutPipe: [Int32] = [-1, -1]
            guard Darwin.pipe(&stdoutPipe) == 0 else { return .unavailable }
            guard let stdoutReadFD = relocateFDAboveStdioIfNeeded(stdoutPipe[0]) else {
                Darwin.close(stdoutPipe[1])
                return .unavailable
            }
            guard let stdoutWriteFD = relocateFDAboveStdioIfNeeded(stdoutPipe[1]) else {
                Darwin.close(stdoutReadFD)
                return .unavailable
            }

            var stderrPipe: [Int32] = [-1, -1]
            guard Darwin.pipe(&stderrPipe) == 0 else {
                Darwin.close(stdoutReadFD)
                Darwin.close(stdoutWriteFD)
                return .unavailable
            }
            guard let stderrReadFD = relocateFDAboveStdioIfNeeded(stderrPipe[0]) else {
                Darwin.close(stderrPipe[1])
                Darwin.close(stdoutReadFD)
                Darwin.close(stdoutWriteFD)
                return .unavailable
            }
            guard let stderrWriteFD = relocateFDAboveStdioIfNeeded(stderrPipe[1]) else {
                Darwin.close(stderrReadFD)
                Darwin.close(stdoutReadFD)
                Darwin.close(stdoutWriteFD)
                return .unavailable
            }

            func closeAllPipes() {
                Darwin.close(stdoutReadFD)
                Darwin.close(stdoutWriteFD)
                Darwin.close(stderrReadFD)
                Darwin.close(stderrWriteFD)
            }

            var fileActions: posix_spawn_file_actions_t?
            guard Darwin.posix_spawn_file_actions_init(&fileActions) == 0 else {
                closeAllPipes()
                return .unavailable
            }
            defer { Darwin.posix_spawn_file_actions_destroy(&fileActions) }

            let actionsConfigured =
                Darwin.posix_spawn_file_actions_addopen(&fileActions, STDIN_FILENO, "/dev/null", O_RDONLY, 0) == 0
                && Darwin.posix_spawn_file_actions_adddup2(&fileActions, stdoutWriteFD, STDOUT_FILENO) == 0
                && Darwin.posix_spawn_file_actions_adddup2(&fileActions, stderrWriteFD, STDERR_FILENO) == 0
                && (stdoutReadFD <= STDERR_FILENO || Darwin.posix_spawn_file_actions_addclose(&fileActions, stdoutReadFD) == 0)
                && (stdoutWriteFD == STDOUT_FILENO || Darwin.posix_spawn_file_actions_addclose(&fileActions, stdoutWriteFD) == 0)
                && (stderrReadFD <= STDERR_FILENO || Darwin.posix_spawn_file_actions_addclose(&fileActions, stderrReadFD) == 0)
                && (stderrWriteFD == STDERR_FILENO || Darwin.posix_spawn_file_actions_addclose(&fileActions, stderrWriteFD) == 0)

            guard actionsConfigured else {
                closeAllPipes()
                return .unavailable
            }

            var spawnAttr: posix_spawnattr_t?
            guard Darwin.posix_spawnattr_init(&spawnAttr) == 0 else {
                closeAllPipes()
                return .unavailable
            }
            defer { Darwin.posix_spawnattr_destroy(&spawnAttr) }

            let spawnFlags = Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETPGROUP)
            guard Darwin.posix_spawnattr_setflags(&spawnAttr, spawnFlags) == 0,
                  Darwin.posix_spawnattr_setpgroup(&spawnAttr, 0) == 0 else {
                closeAllPipes()
                return .unavailable
            }

            let argvStrings = [executablePath] + arguments
            var cArgv: [UnsafeMutablePointer<CChar>?] = argvStrings.map { strdup($0) }
            defer {
                for ptr in cArgv {
                    if let ptr { free(ptr) }
                }
            }
            guard !cArgv.contains(where: { $0 == nil }) else {
                closeAllPipes()
                return .unavailable
            }
            cArgv.append(nil)

            let envStrings = [
                "PATH=/usr/bin:/bin:/usr/sbin:/sbin",
                "LC_ALL=C",
                "GIT_CONFIG_GLOBAL=/dev/null",
                "GIT_CONFIG_NOSYSTEM=1",
                "GIT_NO_LAZY_FETCH=1",
                "GIT_TERMINAL_PROMPT=0",
                "GIT_OPTIONAL_LOCKS=0"
            ]
            var cEnvp: [UnsafeMutablePointer<CChar>?] = envStrings.map { strdup($0) }
            defer {
                for ptr in cEnvp {
                    if let ptr { free(ptr) }
                }
            }
            guard !cEnvp.contains(where: { $0 == nil }) else {
                closeAllPipes()
                return .unavailable
            }
            cEnvp.append(nil)

            let abortedRightBeforeSpawn: Outcome? = stateLock.withLock { state in
                if state.cancelled { return .cancelled }
                if state.timedOut { return .timedOut }
                return nil
            }
            if let abortedRightBeforeSpawn {
                closeAllPipes()
                return abortedRightBeforeSpawn
            }

            var spawnedPID: pid_t = 0
            let spawnResult: Int32 = executablePath.withCString { cPath in
                cArgv.withUnsafeMutableBufferPointer { argvBuf in
                    cEnvp.withUnsafeMutableBufferPointer { envpBuf in
                        Darwin.posix_spawn(
                            &spawnedPID,
                            cPath,
                            &fileActions,
                            &spawnAttr,
                            argvBuf.baseAddress,
                            envpBuf.baseAddress
                        )
                    }
                }
            }

            Darwin.close(stdoutWriteFD)
            Darwin.close(stderrWriteFD)

            guard spawnResult == 0, spawnedPID > 0 else {
                Darwin.close(stdoutReadFD)
                Darwin.close(stderrReadFD)
                return .unavailable
            }

            let childPID = spawnedPID
            let spawnedIdentity = childProcessIdentity(of: childPID)
            let shouldKillImmediately: Bool = stateLock.withLock { state in
                state.pid = childPID
                state.identity = spawnedIdentity
                if spawnedIdentity == nil {
                    _ = reapIfExitedLocked(&state)
                }
                return state.timedOut || state.cancelled
            }
            if shouldKillImmediately {
                terminateProcessSafely(stateLock: stateLock)
            }

            let readResult = readBoundedPipes(
                stdoutFD: stdoutReadFD,
                stderrFD: stderrReadFD,
                maximumStdoutBytes: maximumStdoutBytes,
                stateLock: stateLock
            )
            Darwin.close(stdoutReadFD)
            Darwin.close(stderrReadFD)

            var needsBoundedTerminationReap = false
            switch readResult {
            case .ok:
                break
            case .aborted:
                needsBoundedTerminationReap = true
                terminateProcessSafely(stateLock: stateLock)
            case .exceededLimit:
                needsBoundedTerminationReap = true
                stateLock.withLock { state in
                    state.exceededOutputLimit = true
                }
                terminateProcessSafely(stateLock: stateLock)
            case .readError:
                needsBoundedTerminationReap = true
                terminateProcessSafely(stateLock: stateLock)
            }

            let reapBoundMs: UInt64
            if spawnedIdentity == nil {
                reapBoundMs = identityMissingReapBoundMilliseconds
            } else if needsBoundedTerminationReap {
                reapBoundMs = terminatedReapBoundMilliseconds
            } else {
                reapBoundMs = normalExitReapBoundMilliseconds
            }
            let reaped = waitForChildReap(stateLock: stateLock, maximumWaitMilliseconds: reapBoundMs)
            if !reaped {
                terminateProcessSafely(stateLock: stateLock)
                _ = waitForChildReap(stateLock: stateLock, maximumWaitMilliseconds: terminatedReapBoundMilliseconds)
            }

            let finalState = stateLock.withLock { $0 }
            if finalState.cancelled { return .cancelled }
            if finalState.timedOut { return .timedOut }
            if finalState.exceededOutputLimit { return .exceededOutputLimit }
            guard reaped else { return .unavailable }

            guard case .ok(let stdout, let stderr) = readResult else {
                return .readError
            }

            let waitStatus = finalState.exitStatus
            let terminationSignal = waitStatus & 0x7f
            if terminationSignal == 0 {
                let exitCode = (waitStatus >> 8) & 0xff
                return exitCode == 0
                    ? .succeeded(stdout: stdout, stderr: stderr)
                    : .nonZeroExit(code: exitCode, stdout: stdout, stderr: stderr)
            }
            return .signaled(terminationSignal)
        }

        let timeoutTask = Task.detached(priority: .utility) {
            do {
                try await Task.sleep(for: .seconds(timeout))
            } catch {
                return
            }
            let shouldKill: Bool = stateLock.withLock { state in
                guard !state.reaped else { return false }
                state.timedOut = true
                return state.pid != nil
            }
            if shouldKill {
                terminateProcessSafely(stateLock: stateLock)
            }
        }
        defer { timeoutTask.cancel() }

        return await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            timeoutTask.cancel()
            let shouldKill: Bool = stateLock.withLock { state in
                guard !state.reaped else { return false }
                state.cancelled = true
                return state.pid != nil
            }
            if shouldKill {
                terminateProcessSafely(stateLock: stateLock)
            }
        }
    }
}

import CryptoKit
import Darwin
import Foundation

public struct SemanticVersion: Comparable, CustomStringConvertible, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prereleaseIdentifiers: [String]

    public init?(parsing rawValue: String) {
        var value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.first == "v" || value.first == "V" {
            value.removeFirst()
        }

        let withoutBuild = value.split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false)[0]
        let versionParts = withoutBuild.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let coreParts = versionParts[0].split(separator: ".", omittingEmptySubsequences: false)
        guard coreParts.count == 3,
              coreParts.allSatisfy({ part in
                  !part.isEmpty && part.unicodeScalars.allSatisfy { (48...57).contains($0.value) }
              }),
              let major = Int(coreParts[0]), major >= 0,
              let minor = Int(coreParts[1]), minor >= 0,
              let patch = Int(coreParts[2]), patch >= 0 else {
            return nil
        }

        let prerelease: [String]
        if versionParts.count == 2 {
            prerelease = versionParts[1].split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-"))
            guard !prerelease.isEmpty,
                  prerelease.allSatisfy({ identifier in
                      !identifier.isEmpty
                          && identifier.unicodeScalars.allSatisfy { allowed.contains($0) }
                  }) else {
                return nil
            }
        } else {
            prerelease = []
        }

        self.major = major
        self.minor = minor
        self.patch = patch
        self.prereleaseIdentifiers = prerelease
    }

    public var description: String {
        let core = "\(major).\(minor).\(patch)"
        guard !prereleaseIdentifiers.isEmpty else { return core }
        return core + "-" + prereleaseIdentifiers.joined(separator: ".")
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        let lhsCore = [lhs.major, lhs.minor, lhs.patch]
        let rhsCore = [rhs.major, rhs.minor, rhs.patch]
        if lhsCore != rhsCore {
            return lhsCore.lexicographicallyPrecedes(rhsCore)
        }

        if lhs.prereleaseIdentifiers.isEmpty {
            return false
        }
        if rhs.prereleaseIdentifiers.isEmpty {
            return true
        }

        for (lhsIdentifier, rhsIdentifier) in zip(lhs.prereleaseIdentifiers, rhs.prereleaseIdentifiers) {
            if lhsIdentifier == rhsIdentifier { continue }

            let lhsNumber = Int(lhsIdentifier)
            let rhsNumber = Int(rhsIdentifier)
            switch (lhsNumber, rhsNumber) {
            case let (.some(lhsNumber), .some(rhsNumber)):
                return lhsNumber < rhsNumber
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                return lhsIdentifier.compare(
                    rhsIdentifier,
                    options: [.literal],
                    range: nil,
                    locale: Locale(identifier: "en_US_POSIX")
                ) == .orderedAscending
            }
        }

        return lhs.prereleaseIdentifiers.count < rhs.prereleaseIdentifiers.count
    }
}

public enum AppUpdateSourceKind: String, Codable, Equatable, Sendable {
    case edgeMirror
    case officialWebsite
    case githubReleases

    public var displayName: String {
        switch self {
        case .edgeMirror: return "官方高速镜像"
        case .officialWebsite: return "官网静态源"
        case .githubReleases: return "GitHub Release"
        }
    }
}

public struct AppUpdatePackage: Equatable, Sendable {
    public static let maximumByteCount: Int64 = 512 * 1_024 * 1_024

    public let name: String
    public let downloadURL: URL
    public let fallbackDownloadURLs: [URL]
    public let byteCount: Int64
    public let sha256: String
    /// Asset identity is more precise than the marketing version alone. These
    /// optional fields keep older callers source-compatible while official
    /// Release packages always carry both values.
    public let version: String?
    public let build: String?

    public init(
        name: String,
        downloadURL: URL,
        fallbackDownloadURLs: [URL] = [],
        byteCount: Int64,
        sha256: String,
        version: String? = nil,
        build: String? = nil
    ) {
        self.name = name
        self.downloadURL = downloadURL
        self.fallbackDownloadURLs = fallbackDownloadURLs
        self.byteCount = byteCount
        self.sha256 = sha256
        self.version = version
        self.build = build
    }

    public var candidateDownloadURLs: [URL] {
        var urls: [URL] = []
        var seen = Set<String>()
        for url in [downloadURL] + fallbackDownloadURLs {
            if seen.insert(url.absoluteString).inserted {
                urls.append(url)
            }
        }
        return urls
    }

    /// Prefers China-accessible edge mirror (`dl.cleannest.si`) before GitHub
    /// Releases regardless of which metadata endpoint returned the release.
    public var prioritizedDownloadURLs: [URL] {
        let candidates = candidateDownloadURLs
        let mirrors = candidates.filter {
            $0.host?.lowercased() == GitHubReleaseParser.officialMirrorDownloadHost
        }
        let others = candidates.filter {
            $0.host?.lowercased() != GitHubReleaseParser.officialMirrorDownloadHost
        }
        return mirrors + others
    }

    public func isSameAsset(as other: AppUpdatePackage) -> Bool {
        name == other.name
            && byteCount == other.byteCount
            && sha256.lowercased() == other.sha256.lowercased()
            && version == other.version
            && build == other.build
    }
}

public struct GitHubReleaseInfo: Equatable, Sendable {
    public let version: SemanticVersion
    public let build: String?
    public let tagName: String
    public let title: String
    public let notes: String
    public let pageURL: URL
    public let publishedAt: Date?
    public let installerPackage: AppUpdatePackage?
    public let source: AppUpdateSourceKind

    public init(
        version: SemanticVersion,
        build: String? = nil,
        tagName: String,
        title: String,
        notes: String,
        pageURL: URL,
        publishedAt: Date?,
        installerPackage: AppUpdatePackage? = nil,
        source: AppUpdateSourceKind = .githubReleases
    ) {
        self.version = version
        self.build = build
        self.tagName = tagName
        self.title = title
        self.notes = notes
        self.pageURL = pageURL
        self.publishedAt = publishedAt
        self.installerPackage = installerPackage
        self.source = source
    }

    /// Resolved numeric build identifier from top-level release metadata or the verified `.pkg` filename.
    public var resolvedBuild: String? {
        for raw in [build, installerPackage?.build] {
            if let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
               !trimmed.isEmpty,
               trimmed.allSatisfy(\.isNumber) {
                return trimmed
            }
        }
        return nil
    }
}

public enum GitHubReleaseParsingError: LocalizedError, Equatable, Sendable {
    case responseTooLarge
    case invalidResponse
    case unpublishedRelease
    case invalidVersionTag(String)
    case untrustedReleaseURL
    case invalidInstallerPackage
    case untrustedPackageURL

    public var errorDescription: String? {
        switch self {
        case .responseTooLarge:
            return "GitHub 返回的数据超出允许范围。"
        case .invalidResponse:
            return "GitHub 返回了无法识别的发布信息。"
        case .unpublishedRelease:
            return "GitHub 返回的不是正式公开版本。"
        case .invalidVersionTag(let tag):
            return CoreText.format("GitHub 版本标签格式无法识别：%@", "\(tag)")
        case .untrustedReleaseURL:
            return "GitHub 返回的下载页面不属于 CleanNest 官方仓库。"
        case .invalidInstallerPackage:
            return "GitHub Release 中没有唯一、完整且符合版本命名的 CleanNest 安装包。"
        case .untrustedPackageURL:
            return "安装包下载地址不属于 CleanNest 官方 Release。"
        }
    }
}

public enum GitHubReleaseParser {
    public static let maximumResponseBytes = 1_048_576
    public static let officialMirrorDownloadHost = "dl.cleannest.si"
    public static let officialWebsiteHost = "cleannest.si"

    public static func parse(
        data: Data,
        owner: String,
        repository: String,
        source: AppUpdateSourceKind = .githubReleases
    ) throws -> GitHubReleaseInfo {
        guard data.count <= maximumResponseBytes else {
            throw GitHubReleaseParsingError.responseTooLarge
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let response: ReleaseResponse
        do {
            response = try decoder.decode(ReleaseResponse.self, from: data)
        } catch {
            throw GitHubReleaseParsingError.invalidResponse
        }

        guard !response.draft, !response.prerelease else {
            throw GitHubReleaseParsingError.unpublishedRelease
        }
        guard let version = SemanticVersion(parsing: response.tagName) else {
            throw GitHubReleaseParsingError.invalidVersionTag(response.tagName)
        }
        guard let pageURL = URL(string: response.htmlURL),
              isTrustedReleasePageURL(pageURL, owner: owner, repository: repository, source: source) else {
            throw GitHubReleaseParsingError.untrustedReleaseURL
        }

        let trimmedTitle = (response.name ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNotes = (response.body ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let package = try parseInstallerPackage(
            assets: response.assets,
            version: version,
            tagName: response.tagName,
            owner: owner,
            repository: repository
        )

        let declaredBuild = response.build?.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if let declaredBuild {
            guard let number = AppUpdatePolicy.parseBuildNumber(declaredBuild),
                  package == nil || number == AppUpdatePolicy.parseBuildNumber(package?.build) else {
                throw GitHubReleaseParsingError.invalidInstallerPackage
            }
        }
        let resolvedBuild = declaredBuild ?? package?.build

        return GitHubReleaseInfo(
            version: version,
            build: resolvedBuild,
            tagName: response.tagName,
            title: trimmedTitle.isEmpty ? response.tagName : trimmedTitle,
            notes: String(trimmedNotes.prefix(12_000)),
            pageURL: pageURL,
            publishedAt: response.publishedAt,
            installerPackage: package,
            source: source
        )
    }

    private static func isTrustedReleasePageURL(
        _ url: URL,
        owner: String,
        repository: String,
        source: AppUpdateSourceKind
    ) -> Bool {
        guard hasSecureURLShape(url) else { return false }
        let host = url.host?.lowercased()
        if host == "github.com" {
            let expectedPrefix = "/\(owner)/\(repository)/releases/tag/".lowercased()
            return url.path.lowercased().hasPrefix(expectedPrefix)
        }
        if source != .githubReleases && host == officialWebsiteHost {
            return url.path.isEmpty || url.path == "/" || url.path.lowercased().hasPrefix("/releases")
        }
        return false
    }

    public static func isTrustedPackageURL(
        _ url: URL,
        package: AppUpdatePackage,
        owner: String,
        repository: String,
        tagName: String
    ) -> Bool {
        guard hasSecureURLShape(url), url.query == nil, url.fragment == nil else { return false }
        let host = url.host?.lowercased()
        if host == officialMirrorDownloadHost {
            let expectedMirrorPath = "/releases/download/\(tagName)/\(package.name)"
            return url.path == expectedMirrorPath
        }
        let expectedPath = "/\(owner)/\(repository)/releases/download/\(tagName)/\(package.name)"
        return host == "github.com" && url.path == expectedPath
    }

    public static func isTrustedPackageResponseURL(
        _ url: URL,
        package: AppUpdatePackage,
        owner: String,
        repository: String,
        tagName: String,
        initialHost: String? = nil
    ) -> Bool {
        guard hasSecureURLShape(url) else { return false }
        let host = url.host?.lowercased()
        if host == officialMirrorDownloadHost {
            guard initialHost == nil || initialHost == host else { return false }
            return isTrustedPackageURL(
                url,
                package: package,
                owner: owner,
                repository: repository,
                tagName: tagName
            )
        }
        if host == "github.com" {
            guard initialHost == nil || initialHost == host else { return false }
            return isTrustedPackageURL(
                url,
                package: package,
                owner: owner,
                repository: repository,
                tagName: tagName
            )
        }
        if let initialHost, initialHost != "github.com" {
            return false
        }
        return host == "release-assets.githubusercontent.com"
            || host == "objects.githubusercontent.com"
    }

    private static func hasSecureURLShape(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https"
            && url.host != nil
            && url.port == nil
            && url.user == nil
            && url.password == nil
    }

    private static func parseInstallerPackage(
        assets: [ReleaseAsset]?,
        version: SemanticVersion,
        tagName: String,
        owner: String,
        repository: String
    ) throws -> AppUpdatePackage? {
        guard let assets else { return nil }
        let packageAssets = assets.filter { $0.name.lowercased().hasSuffix(".pkg") }
        guard !packageAssets.isEmpty else { return nil }

        let expectedPrefix = "CleanNest-\(version.description)-"
        let matchingAssets = packageAssets.filter { asset in
            guard asset.name.hasPrefix(expectedPrefix), asset.name.hasSuffix(".pkg") else { return false }
            let build = asset.name.dropFirst(expectedPrefix.count).dropLast(4)
            return AppUpdatePolicy.parseBuildNumber(String(build)) != nil
        }
        guard packageAssets.count == 1, matchingAssets.count == 1,
              let asset = matchingAssets.first,
              asset.state == "uploaded",
              asset.size > 0, asset.size <= AppUpdatePackage.maximumByteCount,
              let digest = asset.digest,
              digest.hasPrefix("sha256:") else {
            throw GitHubReleaseParsingError.invalidInstallerPackage
        }

        let sha256 = String(digest.dropFirst("sha256:".count)).lowercased()
        guard sha256.count == 64,
              sha256.allSatisfy({ $0.isHexDigit }),
              let downloadURL = URL(string: asset.browserDownloadURL) else {
            throw GitHubReleaseParsingError.invalidInstallerPackage
        }
        let build = String(asset.name.dropFirst(expectedPrefix.count).dropLast(4))

        var explicitFallbacks: [URL] = []
        if let rawFallbacks = asset.fallbackDownloadURLs {
            for rawURL in rawFallbacks {
                guard let parsed = URL(string: rawURL) else {
                    throw GitHubReleaseParsingError.untrustedPackageURL
                }
                explicitFallbacks.append(parsed)
            }
        }

        let siblingMirrorURL = URL(
            string: "https://\(officialMirrorDownloadHost)/releases/download/\(tagName)/\(asset.name)"
        )
        let siblingGitHubURL = URL(
            string: "https://github.com/\(owner)/\(repository)/releases/download/\(tagName)/\(asset.name)"
        )
        var fallbacks: [URL] = []
        var seenURLStrings: Set<String> = [downloadURL.absoluteString]
        for candidate in explicitFallbacks + [siblingMirrorURL, siblingGitHubURL].compactMap({ $0 }) {
            if seenURLStrings.insert(candidate.absoluteString).inserted {
                fallbacks.append(candidate)
            }
        }

        let package = AppUpdatePackage(
            name: asset.name,
            downloadURL: downloadURL,
            fallbackDownloadURLs: fallbacks,
            byteCount: asset.size,
            sha256: sha256,
            version: version.description,
            build: build
        )
        for candidateURL in package.candidateDownloadURLs {
            guard isTrustedPackageURL(
                candidateURL,
                package: package,
                owner: owner,
                repository: repository,
                tagName: tagName
            ) else {
                throw GitHubReleaseParsingError.untrustedPackageURL
            }
        }
        return package
    }

    private struct FlexibleBuildValue: Decodable {
        let stringValue: String

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let text = try? container.decode(String.self) {
                stringValue = text
            } else if let number = try? container.decode(Int.self) {
                stringValue = String(number)
            } else {
                throw DecodingError.typeMismatch(
                    String.self,
                    DecodingError.Context(
                        codingPath: decoder.codingPath,
                        debugDescription: "Expected build number as String or Int"
                    )
                )
            }
        }
    }

    private struct ReleaseResponse: Decodable {
        let tagName: String
        let build: FlexibleBuildValue?
        let name: String?
        let body: String?
        let htmlURL: String
        let draft: Bool
        let prerelease: Bool
        let publishedAt: Date?
        let assets: [ReleaseAsset]?

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case build
            case name
            case body
            case htmlURL = "html_url"
            case draft
            case prerelease
            case publishedAt = "published_at"
            case assets
        }
    }

    private struct ReleaseAsset: Decodable {
        let name: String
        let state: String
        let size: Int64
        let digest: String?
        let browserDownloadURL: String
        let fallbackDownloadURLs: [String]?

        enum CodingKeys: String, CodingKey {
            case name
            case state
            case size
            case digest
            case browserDownloadURL = "browser_download_url"
            case fallbackDownloadURLs = "fallback_download_urls"
        }
    }
}

public enum AppUpdateDecision: Equatable, Sendable {
    case updateAvailable
    case upToDate
    case localVersionAhead
}

public enum AppUpdatePolicy {
    public static func decision(
        localVersion rawLocalVersion: String,
        localBuild rawLocalBuild: String? = nil,
        release: GitHubReleaseInfo
    ) throws -> AppUpdateDecision {
        guard let localVersion = SemanticVersion(parsing: rawLocalVersion) else {
            throw GitHubReleaseParsingError.invalidVersionTag(rawLocalVersion)
        }
        if localVersion < release.version { return .updateAvailable }
        if release.version < localVersion { return .localVersionAhead }

        if let localBuild = parseBuildNumber(rawLocalBuild),
           let remoteBuild = parseBuildNumber(release.resolvedBuild) {
            if localBuild < remoteBuild { return .updateAvailable }
            if remoteBuild < localBuild { return .localVersionAhead }
        }
        return .upToDate
    }

    /// Returns true when the running version/build is already at or newer than a cached package target.
    public static func isInstalledVersionAtLeast(
        localVersion rawLocalVersion: String,
        localBuild rawLocalBuild: String?,
        targetVersion rawTargetVersion: String,
        targetBuild rawTargetBuild: String?
    ) -> Bool {
        guard let localVersion = SemanticVersion(parsing: rawLocalVersion),
              let targetVersion = SemanticVersion(parsing: rawTargetVersion) else {
            return false
        }
        if localVersion > targetVersion { return true }
        if localVersion < targetVersion { return false }
        // Missing target build is a legacy version-only manifest. A named
        // build needs positive evidence before deleting an equal-version file.
        guard let rawTargetBuild else { return true }
        guard let localBuild = parseBuildNumber(rawLocalBuild),
              let targetBuild = parseBuildNumber(rawTargetBuild) else { return false }
        return localBuild >= targetBuild
    }

    static func parseBuildNumber(_ raw: String?) -> Int? {
        guard let raw, !raw.isEmpty, raw.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return Int(raw)
    }
}

public enum AppUpdateAutomaticCheckPolicy {
    public static let interval: TimeInterval = 24 * 60 * 60
    public static let startupDelaySeconds: TimeInterval = 15
    public static let launchDebounceInterval: TimeInterval = 5 * 60

    public static func shouldCheck(
        isEnabled: Bool,
        lastAttemptAt: Date?,
        lastSuccessfulAt: Date? = nil,
        nextAllowedAttemptAt: Date? = nil,
        lastCheckedLocalVersion: String? = nil,
        currentLocalVersion: String? = nil,
        now: Date = Date()
    ) -> Bool {
        guard isEnabled else { return false }
        if let nextAllowedAttemptAt, now < nextAllowedAttemptAt { return false }
        // If the running app version changed since the last check (e.g. right after
        // upgrading), allow a fresh check without waiting 24 hours.
        if let lastCheckedLocalVersion,
           let currentLocalVersion,
           !lastCheckedLocalVersion.isEmpty,
           !currentLocalVersion.isEmpty,
           lastCheckedLocalVersion != currentLocalVersion {
            return true
        }
        // Success, not a transient offline attempt, starts the normal 24-hour
        // cadence. Once any success timestamp exists, attempts and expired retry
        // deadlines never replace that reference. Legacy settings without a
        // success timestamp retain their previous last-attempt fallback.
        if let lastSuccessfulAt {
            let elapsed = now.timeIntervalSince(lastSuccessfulAt)
            return elapsed >= interval || elapsed < 0
        }
        if nextAllowedAttemptAt == nil, let lastAttemptAt {
            let elapsed = now.timeIntervalSince(lastAttemptAt)
            if elapsed >= 0 && elapsed < launchDebounceInterval {
                return false
            }
            return elapsed >= interval || elapsed < 0
        }
        return true
    }
}

public enum AppUpdatePresentationSurface: Equatable, Sendable {
    case mainWindow
    case desktopWidgets
    case menuBarOnly
}

public enum AppUpdatePromptDecision: Equatable, Sendable {
    case presentWindow
    case presentMenuBarBannerAndNotification
    case deferUntilIdle
    case suppressSkippedVersion
    case suppressRemindLaterCooldown
    case suppressAlreadyPrompted
}

public enum AppUpdatePromptPolicy {
    public static let remindLaterInterval: TimeInterval = 24 * 60 * 60

    public static func decision(
        releasePromptID: String,
        surface: AppUpdatePresentationSurface,
        hasActiveWriteOperation: Bool,
        skippedVersionID: String?,
        remindLaterUntil: Date?,
        remindLaterVersionID: String?,
        alreadyPromptedVersionID: String?,
        now: Date = Date()
    ) -> AppUpdatePromptDecision {
        if skippedVersionID == releasePromptID {
            return .suppressSkippedVersion
        }
        if let remindLaterUntil,
           now < remindLaterUntil,
           remindLaterVersionID == nil || remindLaterVersionID == releasePromptID {
            return .suppressRemindLaterCooldown
        }
        if alreadyPromptedVersionID == releasePromptID {
            return .suppressAlreadyPrompted
        }
        switch surface {
        case .menuBarOnly:
            return .presentMenuBarBannerAndNotification
        case .mainWindow, .desktopWidgets:
            if hasActiveWriteOperation {
                return .deferUntilIdle
            }
            return .presentWindow
        }
    }
}

public enum AppUpdateRateLimitPolicy {
    public static let fallbackDelay: TimeInterval = 15 * 60
    public static let maximumDelay: TimeInterval = 24 * 60 * 60

    /// A normal 403 is not a rate limit. GitHub's remaining=0, Retry-After and
    /// HTTP 429 are the explicit signals used here.
    public static func retryAt(
        statusCode: Int,
        headers: [String: String],
        now: Date = Date()
    ) -> Date? {
        let normalized = Dictionary(uniqueKeysWithValues: headers.map {
            ($0.key.lowercased(), $0.value.trimmingCharacters(in: .whitespacesAndNewlines))
        })
        let retryAfter = normalized["retry-after"]
        let remainingIsZero = normalized["x-ratelimit-remaining"] == "0"
        guard statusCode == 429 || (statusCode == 403 && (remainingIsZero || retryAfter != nil)) else {
            return nil
        }

        if let retryAfter {
            if let seconds = TimeInterval(retryAfter), seconds >= 0 {
                return now.addingTimeInterval(min(seconds, maximumDelay))
            }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = "EEE',' dd MMM yyyy HH':'mm':'ss zzz"
            if let date = formatter.date(from: retryAfter) { return date }
        }
        if remainingIsZero,
           let rawReset = normalized["x-ratelimit-reset"],
           let epoch = TimeInterval(rawReset) {
            return Date(timeIntervalSince1970: epoch)
        }
        return now.addingTimeInterval(fallbackDelay)
    }
}

public enum AppUpdatePackageVerificationError: LocalizedError, Equatable, Sendable {
    case invalidFile
    case sizeMismatch(expected: Int64, actual: Int64)
    case digestMismatch

    public var errorDescription: String? {
        switch self {
        case .invalidFile:
            return "下载结果不是可读取的普通安装包文件。"
        case .sizeMismatch(let expected, let actual):
            return CoreText.format("安装包大小不匹配：预期 %@ 字节，实际 %@ 字节。", "\(expected)", "\(actual)")
        case .digestMismatch:
            return "安装包 SHA-256 与 GitHub Release 摘要不一致。"
        }
    }
}

public enum AppUpdatePackageVerifier {
    public static func verify(fileAt url: URL, package: AppUpdatePackage) throws {
        guard package.byteCount > 0 else {
            throw AppUpdatePackageVerificationError.invalidFile
        }
        if AppUpdateCacheLocation.contains(url) {
            _ = try AppUpdateCacheDirectory(url.deletingLastPathComponent()).verify(url, package: package)
            return
        }
        let descriptor = url.path.withCString { Darwin.open($0, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC) }
        guard descriptor >= 0 else { throw AppUpdatePackageVerificationError.invalidFile }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        try verify(handle, package: package)
    }

    static func verify(_ handle: FileHandle, package: AppUpdatePackage) throws {
        var info = stat()
        guard package.byteCount > 0, fstat(handle.fileDescriptor, &info) == 0,
              info.st_uid == geteuid(), info.st_nlink == 1,
              (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size >= 0 else {
            throw AppUpdatePackageVerificationError.invalidFile
        }
        let fileSize = UInt64(info.st_size)
        guard fileSize == UInt64(package.byteCount) else {
            throw AppUpdatePackageVerificationError.sizeMismatch(
                expected: package.byteCount,
                actual: fileSize > UInt64(Int64.max) ? Int64.max : Int64(fileSize)
            )
        }
        var hasher = SHA256()
        var remaining = package.byteCount
        while remaining > 0 {
            let block = try handle.read(upToCount: Int(min(remaining, 1_048_576))) ?? Data()
            guard !block.isEmpty else { throw AppUpdatePackageVerificationError.invalidFile }
            hasher.update(data: block)
            remaining -= Int64(block.count)
        }
        guard (try handle.read(upToCount: 1) ?? Data()).isEmpty else {
            throw AppUpdatePackageVerificationError.invalidFile
        }
        let actualDigest = hasher.finalize().map { String(format: "%02x", Int($0)) }.joined()
        guard actualDigest == package.sha256 else {
            throw AppUpdatePackageVerificationError.digestMismatch
        }
    }
}

public struct AppUpdateMetadataEndpoint: Equatable, Sendable {
    public let url: URL
    public let expectedHost: String
    public let source: AppUpdateSourceKind
    public let requestTimeout: TimeInterval
    public let resourceTimeout: TimeInterval

    public init(
        url: URL,
        expectedHost: String,
        source: AppUpdateSourceKind,
        requestTimeout: TimeInterval,
        resourceTimeout: TimeInterval
    ) {
        self.url = url
        self.expectedHost = expectedHost.lowercased()
        self.source = source
        self.requestTimeout = requestTimeout
        self.resourceTimeout = resourceTimeout
    }

    public static func standardEndpoints(
        owner: String = "n9896027",
        repository: String = "CleanNest",
        includeGitHubAPI: Bool = true
    ) -> [AppUpdateMetadataEndpoint] {
        var endpoints: [AppUpdateMetadataEndpoint] = [
            AppUpdateMetadataEndpoint(
                url: URL(string: "https://dl.cleannest.si/releases/latest.json")!,
                expectedHost: GitHubReleaseParser.officialMirrorDownloadHost,
                source: .edgeMirror,
                requestTimeout: 6,
                resourceTimeout: 8
            ),
            AppUpdateMetadataEndpoint(
                url: URL(string: "https://cleannest.si/releases/latest.json")!,
                expectedHost: GitHubReleaseParser.officialWebsiteHost,
                source: .officialWebsite,
                requestTimeout: 6,
                resourceTimeout: 8
            )
        ]
        if includeGitHubAPI {
            endpoints.append(
                AppUpdateMetadataEndpoint(
                    url: URL(string: "https://api.github.com/repos/\(owner)/\(repository)/releases/latest")!,
                    expectedHost: "api.github.com",
                    source: .githubReleases,
                    requestTimeout: 15,
                    resourceTimeout: 20
                )
            )
        }
        return endpoints
    }
}

public struct AppUpdateHTTPMetadataResponse: Sendable {
    public let statusCode: Int
    public let headers: [String: String]
    public let responseURL: URL?
    public let data: Data

    public init(
        statusCode: Int,
        headers: [String: String],
        responseURL: URL?,
        data: Data
    ) {
        self.statusCode = statusCode
        self.headers = headers
        self.responseURL = responseURL
        self.data = data
    }
}

public enum AppUpdateTransportError: Error, Equatable, Sendable {
    case untrustedResponseOrigin
    case rateLimited(retryAt: Date?)
    case serverError(Int)
}

public enum AppUpdateMetadataFailover {
    public static func fetchLatestRelease(
        endpoints: [AppUpdateMetadataEndpoint] = AppUpdateMetadataEndpoint.standardEndpoints(),
        owner: String,
        repository: String,
        now: Date = Date(),
        transport: @Sendable (AppUpdateMetadataEndpoint) async throws -> AppUpdateHTTPMetadataResponse
    ) async throws -> GitHubReleaseInfo? {
        var lastRateLimitError: Error?
        var lastError: Error?

        for endpoint in endpoints {
            try Task.checkCancellation()
            do {
                let response = try await transport(endpoint)
                guard let responseURL = response.responseURL,
                      responseURL.scheme?.lowercased() == "https",
                      responseURL.host?.lowercased() == endpoint.expectedHost,
                      responseURL.port == nil,
                      responseURL.user == nil,
                      responseURL.password == nil else {
                    lastError = AppUpdateTransportError.untrustedResponseOrigin
                    continue
                }

                switch response.statusCode {
                case 200:
                    return try GitHubReleaseParser.parse(
                        data: response.data,
                        owner: owner,
                        repository: repository,
                        source: endpoint.source
                    )
                case 404:
                    if endpoint.source == .githubReleases {
                        return nil
                    }
                    // Mirror not yet populated; fall through cleanly unless GitHub API fallback is disabled.
                    lastError = AppUpdateTransportError.serverError(404)
                    continue
                default:
                    if let retryAt = AppUpdateRateLimitPolicy.retryAt(
                        statusCode: response.statusCode,
                        headers: response.headers,
                        now: now
                    ) {
                        let error = AppUpdateTransportError.rateLimited(retryAt: retryAt)
                        lastRateLimitError = error
                        lastError = error
                    } else {
                        lastError = AppUpdateTransportError.serverError(response.statusCode)
                    }
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
            }
        }

        if let lastRateLimitError {
            throw lastRateLimitError
        }
        if let lastError {
            throw lastError
        }
        return nil
    }
}

public struct AppUpdateContentRange: Equatable, Sendable {
    public let start: Int64
    public let end: Int64
    public let totalLength: Int64?

    public static func parse(_ rawHeader: String?) -> AppUpdateContentRange? {
        guard let rawHeader else { return nil }
        let trimmed = rawHeader.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("bytes ") else { return nil }
        let spec = trimmed.dropFirst(6).trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = spec.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let rangeParts = parts[0].split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard rangeParts.count == 2,
              let start = Int64(rangeParts[0]), start >= 0,
              let end = Int64(rangeParts[1]), end >= start else { return nil }
        let total: Int64?
        if parts[1] == "*" {
            total = nil
        } else {
            guard let parsedTotal = Int64(parts[1]), parsedTotal > end else { return nil }
            total = parsedTotal
        }
        return AppUpdateContentRange(start: start, end: end, totalLength: total)
    }
}

public enum AppUpdatePartialDownloadDecision: Equatable, Sendable {
    case appendFromOffset(Int64)
    case restartFromZero
    case verifyCompletedFile
    case resetPartialAndRetrySameOrigin
    case tryNextOrigin
}

public enum AppUpdatePartialWriteAction: Equatable, Sendable {
    case appendAtOffset(Int64)
    case writeFromZero
    case cancelAndDiscardPartial
}

public struct AppUpdatePartialMetadata: Codable, Equatable, Sendable {
    public let origin: String
    public let strongETag: String?

    public init(origin: String, strongETag: String? = nil) {
        self.origin = origin
        self.strongETag = strongETag
    }
}

public enum AppUpdatePartialOriginDecision: Equatable, Sendable {
    case reusePartial(offset: Int64, strongETag: String?)
    case discardPartialAndStartFresh
}

public enum AppUpdateDownloadRangePlanner {
    public static let retryBackoffNanoseconds: [UInt64] = [
        1_000_000_000,
        2_000_000_000
    ]

    public static func canonicalOrigin(for url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), !scheme.isEmpty,
              let host = url.host?.lowercased(), !host.isEmpty else {
            return nil
        }
        if let port = url.port {
            return "\(scheme)://\(host):\(port)"
        }
        return "\(scheme)://\(host)"
    }

    /// Returns a trimmed strong ETag per RFC 9110 §8.8.3, rejecting weak tags (`W/`).
    public static func normalizedStrongETag(_ rawHeader: String?) -> String? {
        guard let rawHeader else { return nil }
        let trimmed = rawHeader.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("W/") || trimmed.hasPrefix("w/") {
            return nil
        }
        return trimmed
    }

    public static func planPartialReuse(
        existingPartialBytes: Int64,
        recordedMetadata: AppUpdatePartialMetadata?,
        currentOrigin: String?
    ) -> AppUpdatePartialOriginDecision {
        guard existingPartialBytes > 0,
              let currentOrigin, !currentOrigin.isEmpty,
              let recordedMetadata,
              recordedMetadata.origin.lowercased() == currentOrigin.lowercased() else {
            return .discardPartialAndStartFresh
        }
        return .reusePartial(
            offset: existingPartialBytes,
            strongETag: normalizedStrongETag(recordedMetadata.strongETag)
        )
    }

    public static func metadataURL(for partURL: URL) -> URL {
        partURL.appendingPathExtension("meta.json")
    }

    public static func loadPartialMetadata(for partURL: URL) -> AppUpdatePartialMetadata? {
        let metaURL = metadataURL(for: partURL)
        guard let data = try? Data(contentsOf: metaURL) else { return nil }
        return try? JSONDecoder().decode(AppUpdatePartialMetadata.self, from: data)
    }

    public static func savePartialMetadata(
        _ metadata: AppUpdatePartialMetadata,
        for partURL: URL
    ) {
        let metaURL = metadataURL(for: partURL)
        guard let data = try? JSONEncoder().encode(metadata) else { return }
        try? data.write(to: metaURL, options: .atomic)
    }

    public static func removePartialFiles(at partURL: URL) {
        try? FileManager.default.removeItem(at: partURL)
        try? FileManager.default.removeItem(at: metadataURL(for: partURL))
    }

    public static func existingPartialByteCount(at url: URL) -> Int64 {
        var info = stat()
        guard url.path.withCString({ Darwin.lstat($0, &info) }) == 0,
              (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size >= 0 else {
            return 0
        }
        return Int64(info.st_size)
    }

    public static func planResponse(
        statusCode: Int,
        requestedOffset: Int64,
        contentRangeHeader: String?,
        expectedTotalBytes: Int64,
        cachedETag: String? = nil,
        responseETag: String? = nil
    ) -> AppUpdatePartialDownloadDecision {
        switch statusCode {
        case 200:
            return .restartFromZero
        case 206:
            guard requestedOffset > 0,
                  expectedTotalBytes > 0,
                  let range = AppUpdateContentRange.parse(contentRangeHeader),
                  let totalLength = range.totalLength,
                  totalLength == expectedTotalBytes,
                  range.start == requestedOffset else {
                return .tryNextOrigin
            }
            if let responseStrong = normalizedStrongETag(responseETag),
               let cachedStrong = normalizedStrongETag(cachedETag),
               responseStrong != cachedStrong {
                return .resetPartialAndRetrySameOrigin
            }
            return .appendFromOffset(requestedOffset)
        case 416:
            return requestedOffset > 0 ? .verifyCompletedFile : .tryNextOrigin
        default:
            return .tryNextOrigin
        }
    }

    public static func planPartialFileWrite(
        decision: AppUpdatePartialDownloadDecision,
        actualPartialBytes: Int64
    ) -> AppUpdatePartialWriteAction {
        switch decision {
        case .appendFromOffset(let expectedOffset):
            guard expectedOffset > 0, actualPartialBytes == expectedOffset else {
                return .cancelAndDiscardPartial
            }
            return .appendAtOffset(expectedOffset)
        case .restartFromZero:
            return .writeFromZero
        case .verifyCompletedFile, .resetPartialAndRetrySameOrigin, .tryNextOrigin:
            return .cancelAndDiscardPartial
        }
    }

    public static func isRetryableError(_ error: Error) -> Bool {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut,
                 .networkConnectionLost,
                 .cannotConnectToHost,
                 .cannotFindHost,
                 .dnsLookupFailed,
                 .notConnectedToInternet,
                 .secureConnectionFailed,
                 .resourceUnavailable:
                return true
            default:
                return false
            }
        }
        if case let AppUpdateTransportError.serverError(status) = error {
            return status == 408 || status == 429 || (500...599).contains(status)
        }
        return false
    }
}

/// One instance per request, including the streaming download delegate.
public final class UpdateRedirectBudget: @unchecked Sendable {
    public static let maxRedirects = 4
    private let lock = NSLock()
    private var visitedURLs: Set<URL>

    public init(initialURL: URL) { visitedURLs = [initialURL] }

    public func accept(_ url: URL) -> Bool {
        lock.withLock {
            visitedURLs.count <= Self.maxRedirects && visitedURLs.insert(url).inserted
        }
    }
}

public final class UpdateRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let trustedHosts: Set<String>
    private let exactURL: URL?

    private let budget: UpdateRedirectBudget

    public init(trustedHosts: Set<String>, initialURL: URL, exactURL: URL? = nil) {
        budget = UpdateRedirectBudget(initialURL: initialURL)
        self.trustedHosts = Set(trustedHosts.map { $0.lowercased() })
        self.exactURL = exactURL
    }

    public func isAllowedRedirectURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              url.port == nil,
              url.user == nil,
              url.password == nil,
              let host = url.host?.lowercased(),
              trustedHosts.contains(host),
              exactURL.map({ $0 == url }) ?? true else {
            return false
        }
        return true
    }

    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let url = request.url, isAllowedRedirectURL(url), budget.accept(url) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}

public extension URLSession {
    func boundedUpdateBody(
        for request: URLRequest,
        maximumBytes: Int,
        overflowError: Error
    ) async throws -> (Data, HTTPURLResponse) {
        let (bytes, response) = try await self.bytes(for: request)
        guard let response = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        guard response.statusCode == 200 else { return (Data(), response) }
        guard response.expectedContentLength <= Int64(maximumBytes) else { throw overflowError }
        var data = Data()
        if response.expectedContentLength > 0 {
            data.reserveCapacity(min(Int(response.expectedContentLength), maximumBytes))
        } else {
            data.reserveCapacity(min(maximumBytes, 65_536))
        }
        for try await byte in bytes {
            guard data.count < maximumBytes else { throw overflowError }
            data.append(byte)
        }
        return (data, response)
    }
}

public enum AppUpdateCacheLocationError: Error, Equatable, Sendable {
    case unavailable
}

public enum AppUpdateCacheLocation {
    static var updatesURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("CleanNest/Updates", isDirectory: true).standardizedFileURL
    }

    static func contains(_ file: URL) -> Bool {
        file.isFileURL && file.standardizedFileURL.deletingLastPathComponent() == updatesURL
    }

    public static func hasExpectedDirectories(_ updates: URL) -> Bool {
        (try? AppUpdateCacheDirectory(updates)) != nil
    }

    public static func openPartialFile(
        at partURL: URL,
        flags: Int32,
        expectedOffset: Int64
    ) throws -> FileHandle {
        try AppUpdateCacheDirectory(partURL.deletingLastPathComponent())
            .openPartialFile(at: partURL, flags: flags, expectedOffset: expectedOffset)
    }
}

public enum AppUpdateInstallerValidationError: Error, Equatable, Sendable {
    case signatureValidationFailed
    case gatekeeperValidationFailed
    case validationUnavailable(String)
}

public enum AppUpdateInstallerSignaturePolicy {
    public static let expectedTeamIdentifier = "NC33STD88A"

    public static func hasExpectedLeafSigner(
        in pkgutilOutput: String,
        expectedTeamIdentifier: String = expectedTeamIdentifier
    ) -> Bool {
        let lines = pkgutilOutput.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \t")) }
            .filter { !$0.isEmpty }
        guard lines.filter({ $0 == "Certificate Chain:" }).count == 1,
              let chain = lines.firstIndex(of: "Certificate Chain:"), chain + 1 < lines.count,
              lines.filter({ $0.hasPrefix("1.") }).count == 1 else { return false }
        let leaf = lines[chain + 1]
        let prefix = "1. Developer ID Installer: "
        let suffix = " (\(expectedTeamIdentifier))"
        guard leaf.hasPrefix(prefix), leaf.hasSuffix(suffix),
              leaf.count > prefix.count + suffix.count else { return false }
        let name = String(leaf.dropFirst(prefix.count).dropLast(suffix.count))
        return name == name.trimmingCharacters(in: .whitespaces)
            && name.range(of: #"^[\p{L}\p{N}][\p{L}\p{M}\p{N} .,'’&_-]*\z"#, options: .regularExpression) != nil
    }

    public static func validate(
        packageAt url: URL,
        expectedTeamIdentifier: String = expectedTeamIdentifier,
        runChecked: @Sendable (URL, [String], [String: String], TimeInterval) async throws -> CommandResult
    ) async throws -> AppUpdateInstallerTrustEvidence {
        do {
            let result = try await runChecked(
                URL(fileURLWithPath: "/usr/sbin/pkgutil"),
                ["--check-signature", url.path],
                ["LC_ALL": "C"],
                60
            )
            guard result.exitCode == 0, hasExpectedLeafSigner(in: result.standardOutput, expectedTeamIdentifier: expectedTeamIdentifier) else {
                throw AppUpdateInstallerValidationError.signatureValidationFailed
            }
        } catch let error as AppUpdateInstallerValidationError {
            throw error
        } catch CommandRunnerError.nonZeroExit {
            throw AppUpdateInstallerValidationError.signatureValidationFailed
        } catch {
            throw AppUpdateInstallerValidationError.validationUnavailable(error.localizedDescription)
        }

        do {
            let assessment = try await runChecked(
                URL(fileURLWithPath: "/usr/sbin/spctl"),
                ["--assess", "--type", "install", url.path],
                [:],
                60
            )
            guard assessment.exitCode == 0 else { throw CommandRunnerError.nonZeroExit(assessment) }
        } catch CommandRunnerError.nonZeroExit(let result) {
            let detail = (result.standardOutput + "\n" + result.standardError).lowercased()
            if detail.contains("assessment unavailable") || detail.contains("-67030") {
                throw AppUpdateInstallerValidationError.validationUnavailable(
                    result.standardError.isEmpty ? "Gatekeeper 评估服务不可用" : result.standardError
                )
            }
            throw AppUpdateInstallerValidationError.gatekeeperValidationFailed
        } catch {
            throw AppUpdateInstallerValidationError.validationUnavailable(error.localizedDescription)
        }
        return AppUpdateInstallerTrustEvidence(teamIdentifier: expectedTeamIdentifier)
    }
}

import Foundation
import CleanNestCore

enum AppUpdateState: Equatable {
    case idle
    case checking(currentVersion: String)
    case noPublishedRelease(currentVersion: String)
    case updateAvailable(currentVersion: String, release: GitHubReleaseInfo)
    case upToDate(currentVersion: String, release: GitHubReleaseInfo)
    case localVersionAhead(currentVersion: String, release: GitHubReleaseInfo)
    case failed(currentVersion: String, message: String)

    var isChecking: Bool {
        if case .checking = self { return true }
        return false
    }

    var release: GitHubReleaseInfo? {
        switch self {
        case .updateAvailable(_, let release),
             .upToDate(_, let release),
             .localVersionAhead(_, let release):
            return release
        default:
            return nil
        }
    }
}

enum AppUpdateDownloadState: Equatable {
    case idle
    case downloading(package: AppUpdatePackage)
    case verifying(packageURL: URL, package: AppUpdatePackage)
    case readyToInstall(packageURL: URL, package: AppUpdatePackage)
    case installerOpened(packageURL: URL, package: AppUpdatePackage)
    /// An installer-open failure retains the verified URL. Verification or
    /// integrity failures pass nil and require a fresh download.
    case failed(message: String, package: AppUpdatePackage, packageURL: URL? = nil)

    var isBusy: Bool {
        switch self {
        case .downloading, .verifying: return true
        default: return false
        }
    }

    var package: AppUpdatePackage? {
        switch self {
        case .idle:
            return nil
        case .downloading(let package),
             .verifying(_, let package),
             .readyToInstall(_, let package),
             .installerOpened(_, let package),
             .failed(_, let package, _):
            return package
        }
    }

    var packageURL: URL? {
        switch self {
        case .verifying(let url, _),
             .readyToInstall(let url, _),
             .installerOpened(let url, _),
             .failed(_, _, let url?):
            return url
        default:
            return nil
        }
    }

    var canRetryOpeningInstaller: Bool {
        switch self {
        case .failed(_, _, .some): return true
        default: return false
        }
    }
}

enum AppUpdateClientError: LocalizedError {
    case invalidEndpoint
    case invalidResponse
    case untrustedResponseOrigin
    case untrustedDownloadOrigin
    case downloadCacheUnavailable
    case rateLimited(retryAt: Date?)
    case serverError(Int)
    case signatureValidationFailed
    case gatekeeperValidationFailed
    case validationUnavailable(String)
    case installerOpenFailed

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            return CNL10n.string("CleanNest 的官方更新地址无效。")
        case .invalidResponse:
            return CNL10n.string("更新服务器没有返回有效响应。")
        case .untrustedResponseOrigin:
            return CNL10n.string("更新响应没有来自 CleanNest 官方镜像或 GitHub 官方 API。")
        case .untrustedDownloadOrigin:
            return CNL10n.string("安装包下载被重定向到不受信任的地址，已停止下载。")
        case .downloadCacheUnavailable:
            return CNL10n.string("无法创建 CleanNest 更新缓存目录。")
        case .rateLimited(let retryAt):
            if let retryAt {
                return CNL10n.format(
                    "GitHub 暂时限制了检查频率，可在 %@ 后重试。",
                    retryAt.formatted(date: .abbreviated, time: .shortened)
                )
            }
            return CNL10n.string("GitHub 暂时限制了检查频率，请稍后再试。")
        case .serverError(let statusCode):
            return CNL10n.format("更新服务暂时不可用（HTTP %d）。", statusCode)
        case .signatureValidationFailed:
            return CNL10n.string("安装包未通过 CleanNest 团队的 Developer ID Installer 签名校验，已停止安装。")
        case .gatekeeperValidationFailed:
            return CNL10n.string("macOS 已拒绝此安装包的 Gatekeeper 评估，已停止安装。")
        case .validationUnavailable(let detail):
            return CNL10n.format("此 Mac 无法完成安装包校验：%@。这不是“已验证”；可前往官方 Release 页核对后使用系统安装器。", detail)
        case .installerOpenFailed:
            return CNL10n.string("无法打开 macOS 安装器。已验证的安装包仍保留在更新缓存中，你可以重试打开。")
        }
    }
}

func localizedAppUpdateError(_ error: Error) -> String {
    if let parsingError = error as? GitHubReleaseParsingError {
        switch parsingError {
        case .responseTooLarge:
            return CNL10n.string("更新清单数据超出允许范围。")
        case .invalidResponse:
            return CNL10n.string("更新源返回了无法识别的发布信息。")
        case .unpublishedRelease:
            return CNL10n.string("更新源返回的不是正式公开版本。")
        case .invalidVersionTag(let tag):
            return CNL10n.format("发布版本标签格式无法识别：%@", tag)
        case .untrustedReleaseURL:
            return CNL10n.string("返回页面不属于 CleanNest 官方发布地址。")
        case .invalidInstallerPackage:
            return CNL10n.string("发布清单中的安装包命名、大小或 SHA-256 摘要不符合要求，不能自动下载。")
        case .untrustedPackageURL:
            return CNL10n.string("安装包下载地址不属于 CleanNest 官方镜像或 GitHub Release。")
        }
    }
    if let verificationError = error as? AppUpdatePackageVerificationError {
        switch verificationError {
        case .invalidFile:
            return CNL10n.string("下载结果不是可读取的普通安装包文件。")
        case .sizeMismatch:
            return CNL10n.string("安装包实际大小与发布清单不一致，已删除下载文件。")
        case .digestMismatch:
            return CNL10n.string("安装包 SHA-256 与发布清单摘要不一致，已删除下载文件。")
        }
    }
    if let transportError = error as? AppUpdateTransportError {
        switch transportError {
        case .untrustedResponseOrigin:
            return AppUpdateClientError.untrustedResponseOrigin.localizedDescription
        case .rateLimited(let retryAt):
            return AppUpdateClientError.rateLimited(retryAt: retryAt).localizedDescription
        case .serverError(let code):
            return AppUpdateClientError.serverError(code).localizedDescription
        }
    }
    if let clientError = error as? AppUpdateClientError {
        return clientError.localizedDescription
    }
    if error is CancellationError {
        return CNL10n.string("更新操作已取消。")
    }
    if error is URLError {
        return CNL10n.string("无法连接 CleanNest 官方镜像与 GitHub，请检查网络后重试。")
    }
    return error.localizedDescription
}

struct GitHubAppUpdateClient: Sendable {
    static let owner = "n9896027"
    static let repository = "CleanNest"
    static let officialWebsiteDownloadURL = URL(string: "https://cleannest.si/#download")!
    static let releasesPageURL = URL(string: "https://github.com/n9896027/CleanNest/releases")!

    func latestRelease(allowGitHubAPIFallback: Bool = true) async throws -> GitHubReleaseInfo? {
        let endpoints = AppUpdateMetadataEndpoint.standardEndpoints(
            owner: Self.owner,
            repository: Self.repository,
            includeGitHubAPI: allowGitHubAPIFallback
        )
        do {
            return try await AppUpdateMetadataFailover.fetchLatestRelease(
                endpoints: endpoints,
                owner: Self.owner,
                repository: Self.repository
            ) { endpoint in
                do {
                    return try await Self.performMetadataRequest(
                        endpoint: endpoint,
                        bypassSystemProxy: false
                    )
                } catch is CancellationError {
                    throw CancellationError()
                } catch let urlError as URLError where endpoint.source != .githubReleases {
                    _ = urlError
                    return try await Self.performMetadataRequest(
                        endpoint: endpoint,
                        bypassSystemProxy: true
                    )
                }
            }
        } catch let transportError as AppUpdateTransportError {
            switch transportError {
            case .untrustedResponseOrigin:
                throw AppUpdateClientError.untrustedResponseOrigin
            case .rateLimited(let retryAt):
                throw AppUpdateClientError.rateLimited(retryAt: retryAt)
            case .serverError(let code):
                throw AppUpdateClientError.serverError(code)
            }
        }
    }

    private static func performMetadataRequest(
        endpoint: AppUpdateMetadataEndpoint,
        bypassSystemProxy: Bool
    ) async throws -> AppUpdateHTTPMetadataResponse {
        let session = makeMetadataSession(
            endpoint: endpoint,
            bypassSystemProxy: bypassSystemProxy
        )
        defer { session.invalidateAndCancel() }

        var request = URLRequest(url: endpoint.url)
        request.httpMethod = "GET"
        if endpoint.source == .githubReleases {
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("2026-03-10", forHTTPHeaderField: "X-GitHub-Api-Version")
        } else {
            request.setValue("application/json", forHTTPHeaderField: "Accept")
        }
        request.setValue("CleanNest/\(AppMetadata.shortVersion ?? "development")", forHTTPHeaderField: "User-Agent")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AppUpdateClientError.invalidResponse
        }
        var headers: [String: String] = [:]
        for (key, value) in httpResponse.allHeaderFields {
            headers[String(describing: key)] = String(describing: value)
        }
        return AppUpdateHTTPMetadataResponse(
            statusCode: httpResponse.statusCode,
            headers: headers,
            responseURL: httpResponse.url,
            data: data
        )
    }

    func downloadInstallerPackage(
        for release: GitHubReleaseInfo
    ) async throws -> (packageURL: URL, package: AppUpdatePackage) {
        guard let package = release.installerPackage else {
            throw AppUpdateClientError.untrustedDownloadOrigin
        }
        let trustedCandidates = package.prioritizedDownloadURLs.filter { url in
            GitHubReleaseParser.isTrustedPackageURL(
                url,
                package: package,
                owner: Self.owner,
                repository: Self.repository,
                tagName: release.tagName
            )
        }
        guard !trustedCandidates.isEmpty else {
            throw AppUpdateClientError.untrustedDownloadOrigin
        }
        guard let cacheRoot = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            throw AppUpdateClientError.downloadCacheUnavailable
        }

        let updatesDirectory = cacheRoot
            .appendingPathComponent("CleanNest", isDirectory: true)
            .appendingPathComponent("Updates", isDirectory: true)
        try FileManager.default.createDirectory(at: updatesDirectory, withIntermediateDirectories: true)
        let partURL = updatesDirectory.appendingPathComponent(
            "\(package.sha256.prefix(16))-\(package.name).part"
        )
        let packageURL = updatesDirectory.appendingPathComponent(
            "\(package.sha256.prefix(16))-\(package.name)"
        )
        if FileManager.default.fileExists(atPath: packageURL.path) {
            do {
                try await Task.detached(priority: .utility) {
                    try AppUpdatePackageVerifier.verify(fileAt: packageURL, package: package)
                }.value
                return (packageURL, package)
            } catch {
                try? FileManager.default.removeItem(at: packageURL)
            }
        }

        var lastError: Error = AppUpdateClientError.invalidResponse
        let maxAttemptsPerOrigin = 3

        for (originIndex, candidateURL) in trustedCandidates.enumerated() {
            if originIndex > 0 {
                // Never splice Range prefixes across distinct download origins.
                AppUpdateDownloadRangePlanner.removePartialFiles(at: partURL)
            }
            let currentOrigin = AppUpdateDownloadRangePlanner.canonicalOrigin(for: candidateURL)
            let initialHost = candidateURL.host?.lowercased()
            let requestTimeout: TimeInterval = initialHost == GitHubReleaseParser.officialMirrorDownloadHost ? 12 : 30
            let resourceTimeout: TimeInterval = initialHost == GitHubReleaseParser.officialMirrorDownloadHost ? 8 * 60 : 15 * 60

            for attempt in 0..<maxAttemptsPerOrigin {
                try Task.checkCancellation()

                var currentPartialBytes = AppUpdateDownloadRangePlanner.existingPartialByteCount(at: partURL)
                var cachedStrongETag: String?
                if currentPartialBytes > package.byteCount {
                    AppUpdateDownloadRangePlanner.removePartialFiles(at: partURL)
                    currentPartialBytes = 0
                } else if currentPartialBytes == package.byteCount {
                    do {
                        try await Task.detached(priority: .utility) {
                            try AppUpdatePackageVerifier.verify(fileAt: partURL, package: package)
                        }.value
                        try? FileManager.default.removeItem(at: packageURL)
                        try FileManager.default.moveItem(at: partURL, to: packageURL)
                        try? FileManager.default.removeItem(
                            at: AppUpdateDownloadRangePlanner.metadataURL(for: partURL)
                        )
                        return (packageURL, package)
                    } catch {
                        AppUpdateDownloadRangePlanner.removePartialFiles(at: partURL)
                        currentPartialBytes = 0
                    }
                } else if currentPartialBytes > 0 {
                    let recordedMetadata = AppUpdateDownloadRangePlanner.loadPartialMetadata(for: partURL)
                    switch AppUpdateDownloadRangePlanner.planPartialReuse(
                        existingPartialBytes: currentPartialBytes,
                        recordedMetadata: recordedMetadata,
                        currentOrigin: currentOrigin
                    ) {
                    case .reusePartial(let offset, let strongETag):
                        currentPartialBytes = offset
                        cachedStrongETag = strongETag
                    case .discardPartialAndStartFresh:
                        AppUpdateDownloadRangePlanner.removePartialFiles(at: partURL)
                        currentPartialBytes = 0
                        cachedStrongETag = nil
                    }
                } else {
                    try? FileManager.default.removeItem(
                        at: AppUpdateDownloadRangePlanner.metadataURL(for: partURL)
                    )
                }

                let outcome: AppUpdateStreamingDownloadDelegate.Outcome
                do {
                    outcome = try await downloadSingleAttempt(
                        from: candidateURL,
                        partURL: partURL,
                        origin: currentOrigin,
                        requestedOffset: currentPartialBytes,
                        cachedStrongETag: cachedStrongETag,
                        package: package,
                        tagName: release.tagName,
                        requestTimeout: requestTimeout,
                        resourceTimeout: resourceTimeout,
                        bypassSystemProxy: initialHost == GitHubReleaseParser.officialMirrorDownloadHost && attempt > 0
                    )
                } catch is CancellationError {
                    AppUpdateDownloadRangePlanner.removePartialFiles(at: partURL)
                    throw CancellationError()
                } catch let verificationError as AppUpdatePackageVerificationError {
                    AppUpdateDownloadRangePlanner.removePartialFiles(at: partURL)
                    lastError = verificationError
                    break
                } catch {
                    lastError = error
                    if AppUpdateDownloadRangePlanner.isRetryableError(error),
                       attempt + 1 < maxAttemptsPerOrigin {
                        let delay = AppUpdateDownloadRangePlanner.retryBackoffNanoseconds[
                            min(attempt, AppUpdateDownloadRangePlanner.retryBackoffNanoseconds.count - 1)
                        ]
                        try await Task.sleep(nanoseconds: delay)
                        continue
                    }
                    break
                }

                switch outcome {
                case .completedTransfer:
                    do {
                        try Task.checkCancellation()
                        try await Task.detached(priority: .utility) {
                            try AppUpdatePackageVerifier.verify(fileAt: partURL, package: package)
                        }.value
                        try Task.checkCancellation()
                        try? FileManager.default.removeItem(at: packageURL)
                        try FileManager.default.moveItem(at: partURL, to: packageURL)
                        try? FileManager.default.removeItem(
                            at: AppUpdateDownloadRangePlanner.metadataURL(for: partURL)
                        )
                        return (packageURL, package)
                    } catch is CancellationError {
                        AppUpdateDownloadRangePlanner.removePartialFiles(at: partURL)
                        throw CancellationError()
                    } catch {
                        // Fail closed: remove tampered or corrupted partial file before next origin.
                        AppUpdateDownloadRangePlanner.removePartialFiles(at: partURL)
                        lastError = error
                    }
                case .rangeNotSatisfiable416:
                    if (try? await Task.detached(priority: .utility) {
                        try AppUpdatePackageVerifier.verify(fileAt: partURL, package: package)
                    }.value) != nil {
                        try? FileManager.default.removeItem(at: packageURL)
                        try FileManager.default.moveItem(at: partURL, to: packageURL)
                        try? FileManager.default.removeItem(
                            at: AppUpdateDownloadRangePlanner.metadataURL(for: partURL)
                        )
                        return (packageURL, package)
                    }
                    AppUpdateDownloadRangePlanner.removePartialFiles(at: partURL)
                    lastError = AppUpdateClientError.serverError(416)
                    if attempt + 1 < maxAttemptsPerOrigin {
                        continue
                    }
                case .invalidPartialResponse(let retrySameOrigin):
                    AppUpdateDownloadRangePlanner.removePartialFiles(at: partURL)
                    lastError = AppUpdateClientError.invalidResponse
                    if retrySameOrigin, attempt + 1 < maxAttemptsPerOrigin {
                        let delay = AppUpdateDownloadRangePlanner.retryBackoffNanoseconds[
                            min(attempt, AppUpdateDownloadRangePlanner.retryBackoffNanoseconds.count - 1)
                        ]
                        try await Task.sleep(nanoseconds: delay)
                        continue
                    }
                    break
                case .httpError(let statusCode):
                    let err = AppUpdateTransportError.serverError(statusCode)
                    lastError = AppUpdateClientError.serverError(statusCode)
                    if AppUpdateDownloadRangePlanner.isRetryableError(err),
                       attempt + 1 < maxAttemptsPerOrigin {
                        let delay = AppUpdateDownloadRangePlanner.retryBackoffNanoseconds[
                            min(attempt, AppUpdateDownloadRangePlanner.retryBackoffNanoseconds.count - 1)
                        ]
                        try await Task.sleep(nanoseconds: delay)
                        continue
                    }
                    // Non-retryable HTTP (403/404/410) fails over to the next candidate URL immediately.
                    break
                }
            }
        }

        AppUpdateDownloadRangePlanner.removePartialFiles(at: partURL)
        try? FileManager.default.removeItem(at: packageURL)
        throw lastError
    }

    private func downloadSingleAttempt(
        from url: URL,
        partURL: URL,
        origin: String?,
        requestedOffset: Int64,
        cachedStrongETag: String?,
        package: AppUpdatePackage,
        tagName: String,
        requestTimeout: TimeInterval,
        resourceTimeout: TimeInterval,
        bypassSystemProxy: Bool
    ) async throws -> AppUpdateStreamingDownloadDelegate.Outcome {
        let delegate = AppUpdateStreamingDownloadDelegate(
            package: package,
            owner: Self.owner,
            repository: Self.repository,
            tagName: tagName,
            initialHost: url.host?.lowercased(),
            origin: origin,
            partURL: partURL,
            requestedOffset: requestedOffset,
            cachedStrongETag: cachedStrongETag
        )
        let configuration = Self.downloadConfiguration(
            requestTimeout: requestTimeout,
            resourceTimeout: resourceTimeout,
            bypassSystemProxy: bypassSystemProxy
        )
        let session = URLSession(
            configuration: configuration,
            delegate: delegate,
            delegateQueue: nil
        )
        defer { session.invalidateAndCancel() }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        request.setValue("CleanNest/\(AppMetadata.shortVersion ?? "development")", forHTTPHeaderField: "User-Agent")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        if requestedOffset > 0 {
            request.setValue("bytes=\(requestedOffset)-", forHTTPHeaderField: "Range")
        }

        return try await delegate.run(with: session, request: request)
    }

    private static func makeMetadataSession(
        endpoint: AppUpdateMetadataEndpoint,
        bypassSystemProxy: Bool = false
    ) -> URLSession {
        URLSession(
            configuration: downloadConfiguration(
                requestTimeout: endpoint.requestTimeout,
                resourceTimeout: endpoint.resourceTimeout,
                bypassSystemProxy: bypassSystemProxy
            )
        )
    }

    private static func downloadConfiguration(
        requestTimeout: TimeInterval = 30,
        resourceTimeout: TimeInterval = 15 * 60,
        bypassSystemProxy: Bool = false
    ) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = requestTimeout
        configuration.timeoutIntervalForResource = resourceTimeout
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.httpShouldSetCookies = false
        configuration.httpMaximumConnectionsPerHost = 2
        if bypassSystemProxy {
            configuration.connectionProxyDictionary = [:]
        }
        return configuration
    }
}

private final class AppUpdateStreamingDownloadDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    enum Outcome {
        case completedTransfer
        case rangeNotSatisfiable416
        case invalidPartialResponse(retrySameOrigin: Bool)
        case httpError(Int)
    }

    private let lock = NSLock()
    private let package: AppUpdatePackage
    private let owner: String
    private let repository: String
    private let tagName: String
    private let initialHost: String?
    private let origin: String?
    private let partURL: URL
    private let requestedOffset: Int64
    private let cachedStrongETag: String?

    private var continuation: CheckedContinuation<Outcome, Error>?
    private var activeTask: URLSessionDataTask?
    private var fileHandle: FileHandle?
    private var writtenBytesTotal: Int64 = 0
    private var terminalOutcome: Result<Outcome, Error>?

    init(
        package: AppUpdatePackage,
        owner: String,
        repository: String,
        tagName: String,
        initialHost: String?,
        origin: String?,
        partURL: URL,
        requestedOffset: Int64,
        cachedStrongETag: String?
    ) {
        self.package = package
        self.owner = owner
        self.repository = repository
        self.tagName = tagName
        self.initialHost = initialHost
        self.origin = origin
        self.partURL = partURL
        self.requestedOffset = requestedOffset
        self.cachedStrongETag = cachedStrongETag
    }

    func run(with session: URLSession, request: URLRequest) async throws -> Outcome {
        let task = session.dataTask(with: request)
        lock.withLock {
            activeTask = task
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let earlyResult: Result<Outcome, Error>? = lock.withLock {
                    if let terminalOutcome {
                        return terminalOutcome
                    }
                    self.continuation = continuation
                    return nil
                }
                if let earlyResult {
                    continuation.resume(with: earlyResult)
                    return
                }
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    private func finish(_ result: Result<Outcome, Error>) {
        let pendingContinuation: CheckedContinuation<Outcome, Error>? = lock.withLock {
            if let handle = fileHandle {
                try? handle.close()
                fileHandle = nil
            }
            guard terminalOutcome == nil else { return nil }
            terminalOutcome = result
            let cont = continuation
            continuation = nil
            return cont
        }
        pendingContinuation?.resume(with: result)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let url = request.url,
              GitHubReleaseParser.isTrustedPackageResponseURL(
                url,
                package: package,
                owner: owner,
                repository: repository,
                tagName: tagName,
                initialHost: initialHost
              ) else {
            finish(.failure(AppUpdateClientError.untrustedDownloadOrigin))
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let httpResponse = response as? HTTPURLResponse else {
            finish(.failure(AppUpdateClientError.invalidResponse))
            completionHandler(.cancel)
            return
        }
        guard let finalURL = httpResponse.url,
              GitHubReleaseParser.isTrustedPackageResponseURL(
                finalURL,
                package: package,
                owner: owner,
                repository: repository,
                tagName: tagName,
                initialHost: initialHost
              ) else {
            finish(.failure(AppUpdateClientError.untrustedDownloadOrigin))
            completionHandler(.cancel)
            return
        }

        let contentRange = httpResponse.value(forHTTPHeaderField: "Content-Range")
        let responseETag = httpResponse.value(forHTTPHeaderField: "ETag")
        let decision = AppUpdateDownloadRangePlanner.planResponse(
            statusCode: httpResponse.statusCode,
            requestedOffset: requestedOffset,
            contentRangeHeader: contentRange,
            expectedTotalBytes: package.byteCount,
            cachedETag: cachedStrongETag,
            responseETag: responseETag
        )

        switch decision {
        case .appendFromOffset(let offset):
            do {
                let actualOffset = AppUpdateDownloadRangePlanner.existingPartialByteCount(at: partURL)
                guard AppUpdateDownloadRangePlanner.planPartialFileWrite(
                    decision: decision,
                    actualPartialBytes: actualOffset
                ) == .appendAtOffset(offset) else {
                    AppUpdateDownloadRangePlanner.removePartialFiles(at: partURL)
                    finish(.success(.invalidPartialResponse(retrySameOrigin: true)))
                    completionHandler(.cancel)
                    return
                }
                let handle = try FileHandle(forWritingTo: partURL)
                _ = try handle.seekToEnd()
                lock.withLock {
                    fileHandle = handle
                    writtenBytesTotal = offset
                }
                completionHandler(.allow)
            } catch {
                finish(.failure(error))
                completionHandler(.cancel)
            }

        case .restartFromZero:
            do {
                try prepareFreshFile(
                    strongETag: AppUpdateDownloadRangePlanner.normalizedStrongETag(responseETag)
                )
                completionHandler(.allow)
            } catch {
                finish(.failure(error))
                completionHandler(.cancel)
            }

        case .verifyCompletedFile:
            finish(.success(.rangeNotSatisfiable416))
            completionHandler(.cancel)

        case .resetPartialAndRetrySameOrigin:
            AppUpdateDownloadRangePlanner.removePartialFiles(at: partURL)
            finish(.success(.invalidPartialResponse(retrySameOrigin: true)))
            completionHandler(.cancel)

        case .tryNextOrigin:
            if httpResponse.statusCode == 206 {
                AppUpdateDownloadRangePlanner.removePartialFiles(at: partURL)
                finish(.success(.invalidPartialResponse(retrySameOrigin: false)))
            } else {
                finish(.success(.httpError(httpResponse.statusCode)))
            }
            completionHandler(.cancel)
        }
    }

    private func prepareFreshFile(strongETag: String?) throws {
        FileManager.default.createFile(atPath: partURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: partURL)
        try handle.truncate(atOffset: 0)
        if let origin {
            AppUpdateDownloadRangePlanner.savePartialMetadata(
                AppUpdatePartialMetadata(origin: origin, strongETag: strongETag),
                for: partURL
            )
        }
        lock.withLock {
            fileHandle = handle
            writtenBytesTotal = 0
        }
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive data: Data
    ) {
        guard !data.isEmpty else { return }
        do {
            try lock.withLock {
                guard terminalOutcome == nil, let handle = fileHandle else { return }
                let (nextTotal, overflow) = writtenBytesTotal.addingReportingOverflow(Int64(data.count))
                if overflow
                    || nextTotal > package.byteCount
                    || nextTotal > AppUpdatePackage.maximumByteCount {
                    throw AppUpdatePackageVerificationError.sizeMismatch(
                        expected: package.byteCount,
                        actual: overflow ? Int64.max : nextTotal
                    )
                }
                try handle.write(contentsOf: data)
                writtenBytesTotal = nextTotal
            }
        } catch {
            finish(.failure(error))
            dataTask.cancel()
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        if let error {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                finish(.failure(CancellationError()))
            } else {
                finish(.failure(error))
            }
            return
        }
        finish(.success(.completedTransfer))
    }
}

struct AppUpdateInstallerValidator: Sendable {
    static let expectedTeamIdentifier = "NC33STD88A"

    let commandRunner: CommandRunner

    init(commandRunner: CommandRunner = CommandRunner()) {
        self.commandRunner = commandRunner
    }

    /// Uses only /usr/sbin tools shipped with macOS. In particular, this path
    /// never invokes xcrun and therefore cannot trigger a CLT installation
    /// prompt on a clean Mac. Gatekeeper acceptance is evidence of system trust,
    /// not proof that a notarization ticket is stapled locally.
    func validate(packageAt url: URL) async throws -> AppUpdateInstallerTrustEvidence {
        do {
            let result = try await commandRunner.runChecked(
                executable: URL(fileURLWithPath: "/usr/sbin/pkgutil"),
                arguments: ["--check-signature", url.path],
                timeout: 60
            )
            let output = result.standardOutput + "\n" + result.standardError
            let hasExpectedSigner = output
                .split(whereSeparator: \.isNewline)
                .contains { line in
                    line.contains("Developer ID Installer")
                        && line.contains("(\(Self.expectedTeamIdentifier))")
                }
            guard hasExpectedSigner else {
                throw AppUpdateClientError.signatureValidationFailed
            }
        } catch let error as AppUpdateClientError {
            throw error
        } catch CommandRunnerError.nonZeroExit {
            throw AppUpdateClientError.signatureValidationFailed
        } catch {
            throw AppUpdateClientError.validationUnavailable(error.localizedDescription)
        }

        do {
            _ = try await commandRunner.runChecked(
                executable: URL(fileURLWithPath: "/usr/sbin/spctl"),
                arguments: ["--assess", "--type", "install", url.path],
                timeout: 60
            )
        } catch CommandRunnerError.nonZeroExit(let result) {
            let detail = (result.standardOutput + "\n" + result.standardError).lowercased()
            if detail.contains("assessment unavailable") || detail.contains("-67030") {
                throw AppUpdateClientError.validationUnavailable(
                    result.standardError.isEmpty ? "Gatekeeper 评估服务不可用" : result.standardError
                )
            }
            throw AppUpdateClientError.gatekeeperValidationFailed
        } catch {
            throw AppUpdateClientError.validationUnavailable(error.localizedDescription)
        }
        return AppUpdateInstallerTrustEvidence(teamIdentifier: Self.expectedTeamIdentifier)
    }
}

import Foundation
import CleanNestCore

struct AgentRuleCatalogUpdateClient: Sendable {
    enum UpdateError: LocalizedError {
        case invalidResponse
        case notPublished
        case transport(Int)
        case tooLarge
        case invalidArchive
        case untrustedRedirect
        case olderThanCurrent

        var errorDescription: String? {
            switch self {
            case .invalidResponse: return "在线识别规则没有返回有效响应。"
            case .notPublished: return "当前正式版本没有单独的在线规则包，内置规则继续有效。"
            case .transport(let code): return CNL10n.format("在线规则服务暂时不可用（HTTP %d）。", code)
            case .tooLarge: return "在线规则包超过 2 MB 安全上限。"
            case .invalidArchive: return "在线规则归档中只有一个 CleanNestAgentRules.bundle 才能安装。"
            case .untrustedRedirect: return "在线规则下载被重定向到不受信任的地址。"
            case .olderThanCurrent: return "在线规则早于当前已验证规则，已停止降级。"
            }
        }
    }

    private struct Endpoint {
        let url: URL
        let trustedFinalHosts: Set<String>
        let requestTimeout: TimeInterval
        let resourceTimeout: TimeInterval
    }

    private static let candidateEndpoints: [Endpoint] = [
        Endpoint(
            url: URL(string: "https://dl.cleannest.si/releases/latest/download/CleanNestAgentRules.zip")!,
            trustedFinalHosts: ["dl.cleannest.si"],
            requestTimeout: 8,
            resourceTimeout: 20
        ),
        Endpoint(
            url: URL(string: "https://cleannest.si/releases/CleanNestAgentRules.zip")!,
            trustedFinalHosts: ["cleannest.si"],
            requestTimeout: 8,
            resourceTimeout: 20
        ),
        Endpoint(
            url: URL(string: "https://github.com/n9896027/CleanNest/releases/latest/download/CleanNestAgentRules.zip")!,
            trustedFinalHosts: ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"],
            requestTimeout: 25,
            resourceTimeout: 90
        )
    ]

    let store: AgentRuleCatalogStore

    func checkForUpdate(current: AgentRuleCatalog, operation: AgentRuleCatalogStore.Operation) async throws -> AgentRuleCatalog? {
        var lastError: Error = UpdateError.notPublished
        var allNotPublished = true

        for endpoint in Self.candidateEndpoints {
            try Task.checkCancellation()
            let allowsDirectRetry = !endpoint.trustedFinalHosts.contains("github.com")
            let archive: Data
            let response: HTTPURLResponse
            do {
                do {
                    (archive, response) = try await Self.downloadCandidate(
                        endpoint: endpoint,
                        bypassSystemProxy: false
                    )
                } catch is CancellationError {
                    throw CancellationError()
                } catch let urlError as URLError where allowsDirectRetry {
                    _ = urlError
                    (archive, response) = try await Self.downloadCandidate(
                        endpoint: endpoint,
                        bypassSystemProxy: true
                    )
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                allNotPublished = false
                lastError = error
                continue
            }
            if response.statusCode == 404 {
                continue
            }
            guard response.statusCode == 200 else {
                allNotPublished = false
                lastError = UpdateError.transport(response.statusCode)
                continue
            }
            allNotPublished = false
            guard let finalURL = response.url,
                  finalURL.scheme?.lowercased() == "https",
                  finalURL.port == nil,
                  finalURL.user == nil,
                  finalURL.password == nil,
                  let host = finalURL.host?.lowercased(),
                  endpoint.trustedFinalHosts.contains(host) else {
                lastError = UpdateError.untrustedRedirect
                continue
            }
            guard !archive.isEmpty else { throw UpdateError.invalidArchive }

            let workspace = FileManager.default.temporaryDirectory
                .appendingPathComponent("CleanNestAgentRules-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(
                at: workspace,
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700]
            )
            defer { try? FileManager.default.removeItem(at: workspace) }
            let bundle = try await Self.stageBundle(from: archive, in: workspace)
            let catalogStore = store
            let candidate = try await Task.detached(priority: .userInitiated) {
                try catalogStore.inspect(source: bundle)
            }.value
            guard AgentRuleCatalogRollbackPolicy.allowsLoad(candidate: candidate, builtIn: current) else { throw UpdateError.olderThanCurrent }
            guard candidate.revision != current.revision || candidate != current else { return nil }
            return try await Task.detached(priority: .userInitiated) {
                try catalogStore.install(from: bundle, expected: candidate, operation: operation)
            }.value
        }

        if allNotPublished {
            throw UpdateError.notPublished
        }
        throw lastError
    }

    static func stageBundle(from archive: Data, in workspace: URL) async throws -> URL {
        do {
            return try await AgentRuleCatalogArchiveStager.stageBundle(from: archive, in: workspace)
        } catch AgentRuleCatalogArchiveStagingError.invalidArchive {
            throw UpdateError.invalidArchive
        }
    }

    private static func downloadCandidate(
        endpoint: Endpoint,
        bypassSystemProxy: Bool
    ) async throws -> (Data, HTTPURLResponse) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = endpoint.requestTimeout
        configuration.timeoutIntervalForResource = endpoint.resourceTimeout
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.httpShouldSetCookies = false
        if bypassSystemProxy {
            configuration.connectionProxyDictionary = [:]
        }
        let redirectDelegate = UpdateRedirectDelegate(
            trustedHosts: endpoint.trustedFinalHosts, initialURL: endpoint.url
        )
        let session = URLSession(
            configuration: configuration,
            delegate: redirectDelegate,
            delegateQueue: nil
        )
        defer { session.invalidateAndCancel() }

        var request = URLRequest(url: endpoint.url)
        request.setValue("CleanNest/\(AppMetadata.shortVersion ?? "development")", forHTTPHeaderField: "User-Agent")
        return try await session.boundedUpdateBody(
            for: request,
            maximumBytes: AgentRuleCatalogArchiveStager.maximumArchiveBytes,
            overflowError: UpdateError.tooLarge
        )
    }
}

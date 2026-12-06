import CryptoKit
import Foundation
import XCTest
@testable import CleanNestCore

final class AppUpdateTests: XCTestCase {
    func testSemanticVersionComparisonHandlesPrefixBuildAndPrerelease() throws {
        let current = try XCTUnwrap(SemanticVersion(parsing: "0.4.0"))
        let next = try XCTUnwrap(SemanticVersion(parsing: "v0.4.1+universal"))
        let releaseCandidate2 = try XCTUnwrap(SemanticVersion(parsing: "1.0.0-rc.2"))
        let releaseCandidate10 = try XCTUnwrap(SemanticVersion(parsing: "1.0.0-rc.10"))
        let final = try XCTUnwrap(SemanticVersion(parsing: "1.0.0"))

        XCTAssertLessThan(current, next)
        XCTAssertLessThan(releaseCandidate2, releaseCandidate10)
        XCTAssertLessThan(releaseCandidate10, final)
        XCTAssertNil(SemanticVersion(parsing: "main"))
        XCTAssertNil(SemanticVersion(parsing: "1.2"))
    }

    func testReleaseParserAcceptsOnlyOfficialPublishedRepositoryURL() throws {
        let release = try GitHubReleaseParser.parse(
            data: releaseData(tag: "v0.4.1"),
            owner: "n9896027",
            repository: "CleanNest"
        )

        XCTAssertEqual(release.version, SemanticVersion(parsing: "0.4.1"))
        XCTAssertEqual(release.pageURL.host, "github.com")
        XCTAssertNil(release.installerPackage)
        XCTAssertEqual(
            try AppUpdatePolicy.decision(localVersion: "0.4.0", release: release),
            .updateAvailable
        )
        XCTAssertEqual(
            try AppUpdatePolicy.decision(localVersion: "0.4.1", release: release),
            .upToDate
        )
        XCTAssertEqual(
            try AppUpdatePolicy.decision(localVersion: "0.5.0", release: release),
            .localVersionAhead
        )
    }

    func testReleaseParserRejectsDraftPrereleaseAndRedirectedDownloadPage() throws {
        XCTAssertThrowsError(
            try GitHubReleaseParser.parse(
                data: releaseData(tag: "v0.4.1", draft: true),
                owner: "n9896027",
                repository: "CleanNest"
            )
        )
        XCTAssertThrowsError(
            try GitHubReleaseParser.parse(
                data: releaseData(tag: "v0.4.1", prerelease: true),
                owner: "n9896027",
                repository: "CleanNest"
            )
        )
        XCTAssertThrowsError(
            try GitHubReleaseParser.parse(
                data: releaseData(
                    tag: "v0.4.1",
                    htmlURL: "https://example.com/n9896027/CleanNest/releases/tag/v0.4.1"
                ),
                owner: "n9896027",
                repository: "CleanNest"
            )
        )
        XCTAssertThrowsError(
            try GitHubReleaseParser.parse(
                data: releaseData(
                    tag: "v0.4.1",
                    htmlURL: "https://github.com/other/CleanNest/releases/tag/v0.4.1"
                ),
                owner: "n9896027",
                repository: "CleanNest"
            )
        )
    }

    func testReleaseParserAcceptsUniqueVersionedInstallerPackage() throws {
        let release = try GitHubReleaseParser.parse(
            data: releaseData(tag: "v0.4.1", assets: [validAsset()]),
            owner: "n9896027",
            repository: "CleanNest"
        )
        let package = try XCTUnwrap(release.installerPackage)

        XCTAssertEqual(package.name, "CleanNest-0.4.1-51.pkg")
        XCTAssertEqual(package.byteCount, 1_024)
        XCTAssertEqual(package.sha256, String(repeating: "a", count: 64))
        XCTAssertTrue(
            GitHubReleaseParser.isTrustedPackageURL(
                package.downloadURL,
                package: package,
                owner: "n9896027",
                repository: "CleanNest",
                tagName: release.tagName
            )
        )
        XCTAssertTrue(
            GitHubReleaseParser.isTrustedPackageResponseURL(
                URL(string: "https://release-assets.githubusercontent.com/github-production-release-asset/asset?signature=redacted")!,
                package: package,
                owner: "n9896027",
                repository: "CleanNest",
                tagName: release.tagName
            )
        )
        XCTAssertFalse(
            GitHubReleaseParser.isTrustedPackageResponseURL(
                URL(string: "https://example.com/CleanNest.pkg")!,
                package: package,
                owner: "n9896027",
                repository: "CleanNest",
                tagName: release.tagName
            )
        )
    }

    func testReleaseParserAllowsReleaseWithoutInstallerAssets() throws {
        let release = try GitHubReleaseParser.parse(
            data: releaseData(
                tag: "v0.4.1",
                assets: [[
                    "name": "SHA256SUMS",
                    "state": "uploaded",
                    "size": 100,
                    "digest": "sha256:\(String(repeating: "a", count: 64))",
                    "browser_download_url": "https://github.com/n9896027/CleanNest/releases/download/v0.4.1/SHA256SUMS"
                ]]
            ),
            owner: "n9896027",
            repository: "CleanNest"
        )

        XCTAssertNil(release.installerPackage)
    }

    func testReleaseParserRejectsUntrustedInstallerURL() {
        var asset = validAsset()
        asset["browser_download_url"] = "https://example.com/n9896027/CleanNest/releases/download/v0.4.1/CleanNest-0.4.1-51.pkg"

        XCTAssertThrowsError(
            try GitHubReleaseParser.parse(
                data: releaseData(tag: "v0.4.1", assets: [asset]),
                owner: "n9896027",
                repository: "CleanNest"
            )
        ) { error in
            XCTAssertEqual(error as? GitHubReleaseParsingError, .untrustedPackageURL)
        }
    }

    func testReleaseParserRejectsBadDigestDuplicateAndWrongNamedPackages() {
        var badDigest = validAsset()
        badDigest["digest"] = "sha256:not-a-sha256"
        assertInvalidPackage(assets: [badDigest])

        var missingDigest = validAsset()
        missingDigest.removeValue(forKey: "digest")
        assertInvalidPackage(assets: [missingDigest])

        var duplicate = validAsset()
        duplicate["browser_download_url"] = "https://github.com/n9896027/CleanNest/releases/download/v0.4.1/CleanNest-0.4.1-52.pkg"
        duplicate["name"] = "CleanNest-0.4.1-52.pkg"
        assertInvalidPackage(assets: [validAsset(), duplicate])

        var wrongName = validAsset()
        wrongName["name"] = "Other-0.4.1-51.pkg"
        wrongName["browser_download_url"] = "https://github.com/n9896027/CleanNest/releases/download/v0.4.1/Other-0.4.1-51.pkg"
        assertInvalidPackage(assets: [wrongName])
    }

    func testReleaseParserRejectsInvalidInstallerSizeAndUploadState() {
        var empty = validAsset()
        empty["size"] = 0
        assertInvalidPackage(assets: [empty])

        var oversized = validAsset()
        oversized["size"] = AppUpdatePackage.maximumByteCount + 1
        assertInvalidPackage(assets: [oversized])

        var pending = validAsset()
        pending["state"] = "open"
        assertInvalidPackage(assets: [pending])
    }

    func testAutomaticCheckPolicyUsesTwentyFourHourInterval() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let recent = now.addingTimeInterval(-23 * 60 * 60)
        let old = now.addingTimeInterval(-24 * 60 * 60)

        XCTAssertFalse(AppUpdateAutomaticCheckPolicy.shouldCheck(isEnabled: false, lastAttemptAt: nil, now: now))
        XCTAssertTrue(AppUpdateAutomaticCheckPolicy.shouldCheck(isEnabled: true, lastAttemptAt: nil, now: now))
        XCTAssertFalse(AppUpdateAutomaticCheckPolicy.shouldCheck(isEnabled: true, lastAttemptAt: recent, now: now))
        XCTAssertTrue(AppUpdateAutomaticCheckPolicy.shouldCheck(isEnabled: true, lastAttemptAt: old, now: now))
        XCTAssertTrue(AppUpdateAutomaticCheckPolicy.shouldCheck(isEnabled: true, lastAttemptAt: now.addingTimeInterval(60), now: now))
    }

    func testPackageVerifierChecksSizeAndSHA256() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestUpdateTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let fileURL = root.appendingPathComponent("CleanNest.pkg")
        let bytes = Data("CleanNest signed package fixture".utf8)
        try bytes.write(to: fileURL)
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let package = AppUpdatePackage(
            name: "CleanNest-0.4.1-51.pkg",
            downloadURL: URL(string: "https://github.com/n9896027/CleanNest/releases/download/v0.4.1/CleanNest-0.4.1-51.pkg")!,
            byteCount: Int64(bytes.count),
            sha256: digest
        )

        XCTAssertNoThrow(try AppUpdatePackageVerifier.verify(fileAt: fileURL, package: package))

        try Data("tampered".utf8).write(to: fileURL)
        XCTAssertThrowsError(try AppUpdatePackageVerifier.verify(fileAt: fileURL, package: package)) { error in
            guard case AppUpdatePackageVerificationError.sizeMismatch = error else {
                return XCTFail("Expected size mismatch, got \(error)")
            }
        }

        try Data(repeating: 0, count: bytes.count).write(to: fileURL)
        XCTAssertThrowsError(try AppUpdatePackageVerifier.verify(fileAt: fileURL, package: package)) { error in
            XCTAssertEqual(error as? AppUpdatePackageVerificationError, .digestMismatch)
        }

        let invalidPackage = AppUpdatePackage(
            name: package.name,
            downloadURL: package.downloadURL,
            byteCount: -1,
            sha256: package.sha256
        )
        XCTAssertThrowsError(try AppUpdatePackageVerifier.verify(fileAt: fileURL, package: invalidPackage)) { error in
            XCTAssertEqual(error as? AppUpdatePackageVerificationError, .invalidFile)
        }
    }

    func testRateLimitPolicyDistinguishesOrdinary403AndHonorsRetrySignals() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        XCTAssertNil(AppUpdateRateLimitPolicy.retryAt(
            statusCode: 403,
            headers: ["X-RateLimit-Remaining": "17"],
            now: now
        ))
        XCTAssertEqual(
            AppUpdateRateLimitPolicy.retryAt(
                statusCode: 403,
                headers: ["retry-after": "120"],
                now: now
            ),
            now.addingTimeInterval(120)
        )
        XCTAssertEqual(
            AppUpdateRateLimitPolicy.retryAt(
                statusCode: 429,
                headers: [:],
                now: now
            ),
            now.addingTimeInterval(AppUpdateRateLimitPolicy.fallbackDelay)
        )
        XCTAssertEqual(
            AppUpdateRateLimitPolicy.retryAt(
                statusCode: 403,
                headers: [
                    "X-RateLimit-Remaining": "0",
                    "X-RateLimit-Reset": "2000000300"
                ],
                now: now
            ),
            Date(timeIntervalSince1970: 2_000_000_300)
        )
    }

    func testAutomaticPolicyUsesSuccessAndRetryDeadlineRatherThanBlockingOnFailure() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let failedAttempt = now.addingTimeInterval(-60)
        XCTAssertTrue(AppUpdateAutomaticCheckPolicy.shouldCheck(
            isEnabled: true,
            lastAttemptAt: failedAttempt,
            lastSuccessfulAt: now.addingTimeInterval(-25 * 3_600),
            now: now
        ))
        XCTAssertFalse(AppUpdateAutomaticCheckPolicy.shouldCheck(
            isEnabled: true,
            lastAttemptAt: failedAttempt,
            lastSuccessfulAt: now.addingTimeInterval(-3_600),
            now: now
        ))
        XCTAssertFalse(AppUpdateAutomaticCheckPolicy.shouldCheck(
            isEnabled: true,
            lastAttemptAt: failedAttempt,
            nextAllowedAttemptAt: now.addingTimeInterval(60),
            now: now
        ))
        XCTAssertTrue(AppUpdateAutomaticCheckPolicy.shouldCheck(
            isEnabled: true,
            lastAttemptAt: failedAttempt,
            nextAllowedAttemptAt: now.addingTimeInterval(-1),
            now: now
        ))
    }

    func testVerifiedPackagePersistsTrustAndRejectsMissingChangedOrDifferentAsset() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestVerifiedPackageTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("CleanNest-0.12.3-53.pkg")
        let bytes = Data("signed package fixture".utf8)
        try bytes.write(to: url)
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let package = AppUpdatePackage(
            name: url.lastPathComponent,
            downloadURL: URL(string: "https://github.com/n9896027/CleanNest/releases/download/v0.12.3/CleanNest-0.12.3-53.pkg")!,
            byteCount: Int64(bytes.count),
            sha256: digest,
            version: "0.12.3",
            build: "53"
        )
        let release = GitHubReleaseInfo(
            version: SemanticVersion(parsing: "0.12.3")!,
            tagName: "v0.12.3",
            title: "CleanNest 0.12.3",
            notes: "fixture",
            pageURL: URL(string: "https://github.com/n9896027/CleanNest/releases/tag/v0.12.3")!,
            publishedAt: nil,
            installerPackage: package
        )
        let verified = try VerifiedAppUpdatePackage(
            releaseVersion: "0.12.3",
            releaseBuild: "53",
            package: package,
            fileURL: url,
            trust: AppUpdateInstallerTrustEvidence(teamIdentifier: "NC33STD88A")
        )
        XCTAssertTrue(verified.matches(release: release))
        XCTAssertNoThrow(try verified.revalidate())
        let decoded = try JSONDecoder().decode(
            VerifiedAppUpdatePackage.self,
            from: JSONEncoder().encode(verified)
        )
        XCTAssertNoThrow(try decoded.revalidate())
        XCTAssertFalse(decoded.trust.developerIDInstallerVerified == false)

        let changedPackage = AppUpdatePackage(
            name: "CleanNest-0.12.3-54.pkg",
            downloadURL: URL(string: "https://github.com/n9896027/CleanNest/releases/download/v0.12.3/CleanNest-0.12.3-54.pkg")!,
            byteCount: package.byteCount,
            sha256: package.sha256,
            version: "0.12.3",
            build: "54"
        )
        let changedRelease = GitHubReleaseInfo(
            version: release.version,
            tagName: release.tagName,
            title: release.title,
            notes: release.notes,
            pageURL: release.pageURL,
            publishedAt: nil,
            installerPackage: changedPackage
        )
        XCTAssertFalse(verified.matches(release: changedRelease))

        try Data(repeating: 0, count: bytes.count).write(to: url)
        XCTAssertThrowsError(try verified.revalidate())
        try FileManager.default.removeItem(at: url)
        XCTAssertThrowsError(try verified.revalidate()) { error in
            XCTAssertEqual(error as? AppUpdateCachedPackageError, .missingOrChanged)
        }
    }

    func testMirrorManifestParsingAndPrioritizedCandidateURLs() throws {
        let mirrorAsset: [String: Any] = [
            "name": "CleanNest-0.14.9-74.pkg",
            "state": "uploaded",
            "size": 2_048,
            "digest": "sha256:\(String(repeating: "b", count: 64))",
            "browser_download_url": "https://dl.cleannest.si/releases/download/v0.14.9/CleanNest-0.14.9-74.pkg",
            "fallback_download_urls": [
                "https://github.com/n9896027/CleanNest/releases/download/v0.14.9/CleanNest-0.14.9-74.pkg"
            ]
        ]
        let data = releaseData(tag: "v0.14.9", assets: [mirrorAsset])
        let mirrorRelease = try GitHubReleaseParser.parse(
            data: data,
            owner: "n9896027",
            repository: "CleanNest",
            source: .edgeMirror
        )
        XCTAssertEqual(mirrorRelease.source, .edgeMirror)
        let pkg = try XCTUnwrap(mirrorRelease.installerPackage)
        XCTAssertEqual(pkg.prioritizedDownloadURLs.map(\.host), ["dl.cleannest.si", "github.com"])
        XCTAssertFalse(
            GitHubReleaseParser.isTrustedPackageResponseURL(
                URL(string: "https://objects.githubusercontent.com/attacker.pkg")!,
                package: pkg,
                owner: "n9896027",
                repository: "CleanNest",
                tagName: "v0.14.9",
                initialHost: "dl.cleannest.si"
            )
        )

        var badFallback = mirrorAsset
        badFallback["fallback_download_urls"] = ["https://evil.example.com/CleanNest-0.14.9-74.pkg"]
        XCTAssertThrowsError(
            try GitHubReleaseParser.parse(
                data: releaseData(tag: "v0.14.9", assets: [badFallback]),
                owner: "n9896027",
                repository: "CleanNest",
                source: .edgeMirror
            )
        ) { error in
            XCTAssertEqual(error as? GitHubReleaseParsingError, .untrustedPackageURL)
        }

        // Cache remains valid across mirror and GitHub origins when digest/build match.
        let githubOnlyPkg = AppUpdatePackage(
            name: pkg.name,
            downloadURL: URL(string: "https://github.com/n9896027/CleanNest/releases/download/v0.14.9/CleanNest-0.14.9-74.pkg")!,
            fallbackDownloadURLs: [pkg.downloadURL],
            byteCount: pkg.byteCount,
            sha256: pkg.sha256,
            version: pkg.version,
            build: pkg.build
        )
        XCTAssertTrue(pkg.isSameAsset(as: githubOnlyPkg))
        XCTAssertEqual(githubOnlyPkg.prioritizedDownloadURLs.map(\.host), ["dl.cleannest.si", "github.com"])
    }

    func testMetadataFailoverFallsThroughMirrorTimeoutAndNotFoundToGitHub() async throws {
        let validData = releaseData(tag: "v0.14.9", assets: [[
            "name": "CleanNest-0.14.9-74.pkg",
            "state": "uploaded",
            "size": 1_024,
            "digest": "sha256:\(String(repeating: "c", count: 64))",
            "browser_download_url": "https://github.com/n9896027/CleanNest/releases/download/v0.14.9/CleanNest-0.14.9-74.pkg"
        ]])

        let recorder = MetadataHostRecorder()
        let release = try await AppUpdateMetadataFailover.fetchLatestRelease(
            owner: "n9896027",
            repository: "CleanNest"
        ) { endpoint in
            recorder.append(endpoint.expectedHost)
            switch endpoint.source {
            case .edgeMirror:
                throw URLError(.timedOut)
            case .officialWebsite:
                return AppUpdateHTTPMetadataResponse(
                    statusCode: 404,
                    headers: [:],
                    responseURL: endpoint.url,
                    data: Data()
                )
            case .githubReleases:
                return AppUpdateHTTPMetadataResponse(
                    statusCode: 200,
                    headers: [:],
                    responseURL: endpoint.url,
                    data: validData
                )
            }
        }

        XCTAssertEqual(recorder.snapshot(), ["dl.cleannest.si", "cleannest.si", "api.github.com"])
        XCTAssertEqual(release?.source, .githubReleases)
        XCTAssertEqual(release?.installerPackage?.prioritizedDownloadURLs.first?.host, "dl.cleannest.si")
    }

    func testStandardEndpointsWithoutGitHubAPISucceedsOnMirrorAndThrowsOnMirror404() async throws {
        let mirrorOnlyEndpoints = AppUpdateMetadataEndpoint.standardEndpoints(
            owner: "n9896027",
            repository: "CleanNest",
            includeGitHubAPI: false
        )
        XCTAssertEqual(mirrorOnlyEndpoints.map(\.expectedHost), ["dl.cleannest.si", "cleannest.si"])

        let validData = releaseData(tag: "v0.14.9", assets: [[
            "name": "CleanNest-0.14.9-74.pkg",
            "state": "uploaded",
            "size": 1_024,
            "digest": "sha256:\(String(repeating: "d", count: 64))",
            "browser_download_url": "https://dl.cleannest.si/releases/download/v0.14.9/CleanNest-0.14.9-74.pkg",
            "fallback_download_urls": [
                "https://github.com/n9896027/CleanNest/releases/download/v0.14.9/CleanNest-0.14.9-74.pkg"
            ]
        ]])

        let hitRecorder = MetadataHostRecorder()
        let mirrorRelease = try await AppUpdateMetadataFailover.fetchLatestRelease(
            endpoints: mirrorOnlyEndpoints,
            owner: "n9896027",
            repository: "CleanNest"
        ) { endpoint in
            hitRecorder.append(endpoint.expectedHost)
            return AppUpdateHTTPMetadataResponse(
                statusCode: 200,
                headers: [:],
                responseURL: endpoint.url,
                data: validData
            )
        }
        XCTAssertEqual(hitRecorder.snapshot(), ["dl.cleannest.si"])
        XCTAssertEqual(mirrorRelease?.source, .edgeMirror)

        let missRecorder = MetadataHostRecorder()
        do {
            _ = try await AppUpdateMetadataFailover.fetchLatestRelease(
                endpoints: mirrorOnlyEndpoints,
                owner: "n9896027",
                repository: "CleanNest"
            ) { endpoint in
                missRecorder.append(endpoint.expectedHost)
                return AppUpdateHTTPMetadataResponse(
                    statusCode: 404,
                    headers: [:],
                    responseURL: endpoint.url,
                    data: Data()
                )
            }
            XCTFail("Expected serverError(404) when all mirror endpoints return 404 without GitHub fallback")
        } catch let error as AppUpdateTransportError {
            XCTAssertEqual(error, .serverError(404))
        }
        XCTAssertEqual(missRecorder.snapshot(), ["dl.cleannest.si", "cleannest.si"])
    }

    private final class MetadataHostRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private var hosts: [String] = []

        func append(_ host: String) {
            lock.withLock { hosts.append(host) }
        }

        func snapshot() -> [String] {
            lock.withLock { hosts }
        }
    }

    func testDownloadRangePlannerHandles206Resume200ResetAnd416Verification() {
        XCTAssertEqual(
            AppUpdateDownloadRangePlanner.planResponse(
                statusCode: 206,
                requestedOffset: 1_024,
                contentRangeHeader: "bytes 1024-4095/4096",
                expectedTotalBytes: 4_096
            ),
            .appendFromOffset(1_024)
        )
        XCTAssertEqual(
            AppUpdateDownloadRangePlanner.planResponse(
                statusCode: 200,
                requestedOffset: 1_024,
                contentRangeHeader: nil,
                expectedTotalBytes: 4_096
            ),
            .restartFromZero
        )
        XCTAssertEqual(
            AppUpdateDownloadRangePlanner.planResponse(
                statusCode: 416,
                requestedOffset: 4_096,
                contentRangeHeader: "bytes */4096",
                expectedTotalBytes: 4_096
            ),
            .verifyCompletedFile
        )
        XCTAssertEqual(
            AppUpdateDownloadRangePlanner.planResponse(
                statusCode: 206,
                requestedOffset: 1_024,
                contentRangeHeader: "bytes 0-4095/9999",
                expectedTotalBytes: 4_096
            ),
            .tryNextOrigin
        )
        XCTAssertEqual(
            AppUpdateDownloadRangePlanner.planResponse(
                statusCode: 206,
                requestedOffset: 1_024,
                contentRangeHeader: "bytes 1024-2047/9999",
                expectedTotalBytes: 4_096
            ),
            .tryNextOrigin
        )
        XCTAssertTrue(AppUpdateDownloadRangePlanner.isRetryableError(URLError(.timedOut)))
        XCTAssertFalse(AppUpdateDownloadRangePlanner.isRetryableError(AppUpdateTransportError.serverError(404)))
    }

    func testDownloadRangePlannerFailsClosedOnMissingMalformedOrMismatched206() {
        // Missing Content-Range on 206 must fail closed, never append.
        XCTAssertEqual(
            AppUpdateDownloadRangePlanner.planResponse(
                statusCode: 206,
                requestedOffset: 1_024,
                contentRangeHeader: nil,
                expectedTotalBytes: 4_096
            ),
            .tryNextOrigin
        )
        // Malformed or unknown total ("*") Content-Range must fail closed.
        XCTAssertEqual(
            AppUpdateDownloadRangePlanner.planResponse(
                statusCode: 206,
                requestedOffset: 1_024,
                contentRangeHeader: "bytes 1024-4095/*",
                expectedTotalBytes: 4_096
            ),
            .tryNextOrigin
        )
        XCTAssertEqual(
            AppUpdateDownloadRangePlanner.planResponse(
                statusCode: 206,
                requestedOffset: 1_024,
                contentRangeHeader: "items 1024-4095/4096",
                expectedTotalBytes: 4_096
            ),
            .tryNextOrigin
        )
        // Start offset mismatch with matching total length must never restartFromZero on a 206 body.
        XCTAssertEqual(
            AppUpdateDownloadRangePlanner.planResponse(
                statusCode: 206,
                requestedOffset: 1_024,
                contentRangeHeader: "bytes 512-4095/4096",
                expectedTotalBytes: 4_096
            ),
            .tryNextOrigin
        )
        // Unexpected 206 when requesting from offset 0 must fail closed.
        XCTAssertEqual(
            AppUpdateDownloadRangePlanner.planResponse(
                statusCode: 206,
                requestedOffset: 0,
                contentRangeHeader: "bytes 0-4095/4096",
                expectedTotalBytes: 4_096
            ),
            .tryNextOrigin
        )
        // Partial file offset mismatch at write time must cancel and discard partial, never write to offset 0.
        XCTAssertEqual(
            AppUpdateDownloadRangePlanner.planPartialFileWrite(
                decision: .appendFromOffset(1_024),
                actualPartialBytes: 1_024
            ),
            .appendAtOffset(1_024)
        )
        XCTAssertEqual(
            AppUpdateDownloadRangePlanner.planPartialFileWrite(
                decision: .appendFromOffset(1_024),
                actualPartialBytes: 512
            ),
            .cancelAndDiscardPartial
        )
        XCTAssertEqual(
            AppUpdateDownloadRangePlanner.planPartialFileWrite(
                decision: .appendFromOffset(1_024),
                actualPartialBytes: 0
            ),
            .cancelAndDiscardPartial
        )
        XCTAssertEqual(
            AppUpdateDownloadRangePlanner.planPartialFileWrite(
                decision: .restartFromZero,
                actualPartialBytes: 512
            ),
            .writeFromZero
        )
    }

    func testDownloadRangePlannerClearsPartialAcrossOriginsAndValidatesStrongETag() throws {
        let mirrorURL = URL(string: "https://dl.cleannest.si/releases/download/v0.15.0/CleanNest-0.15.0-75.pkg")!
        let githubURL = URL(string: "https://github.com/n9896027/CleanNest/releases/download/v0.15.0/CleanNest-0.15.0-75.pkg")!
        let mirrorOrigin = AppUpdateDownloadRangePlanner.canonicalOrigin(for: mirrorURL)
        let githubOrigin = AppUpdateDownloadRangePlanner.canonicalOrigin(for: githubURL)

        XCTAssertEqual(mirrorOrigin, "https://dl.cleannest.si")
        XCTAssertEqual(githubOrigin, "https://github.com")

        // Cross-origin switch must discard existing partial rather than splicing prefixes.
        let mirrorMeta = AppUpdatePartialMetadata(origin: "https://dl.cleannest.si", strongETag: "\"etag-v1\"")
        XCTAssertEqual(
            AppUpdateDownloadRangePlanner.planPartialReuse(
                existingPartialBytes: 1_024,
                recordedMetadata: mirrorMeta,
                currentOrigin: githubOrigin
            ),
            .discardPartialAndStartFresh
        )
        // Legacy partial without origin metadata must also fail closed and start fresh.
        XCTAssertEqual(
            AppUpdateDownloadRangePlanner.planPartialReuse(
                existingPartialBytes: 1_024,
                recordedMetadata: nil,
                currentOrigin: mirrorOrigin
            ),
            .discardPartialAndStartFresh
        )
        // Same-origin partial with strong ETag is eligible for Range resume.
        XCTAssertEqual(
            AppUpdateDownloadRangePlanner.planPartialReuse(
                existingPartialBytes: 1_024,
                recordedMetadata: mirrorMeta,
                currentOrigin: mirrorOrigin
            ),
            .reusePartial(offset: 1_024, strongETag: "\"etag-v1\"")
        )

        // Same-origin 206 with matching strong ETag allows resume.
        XCTAssertEqual(
            AppUpdateDownloadRangePlanner.planResponse(
                statusCode: 206,
                requestedOffset: 1_024,
                contentRangeHeader: "bytes 1024-4095/4096",
                expectedTotalBytes: 4_096,
                cachedETag: "\"etag-v1\"",
                responseETag: "\"etag-v1\""
            ),
            .appendFromOffset(1_024)
        )
        // Same-origin 206 with conflicting strong ETag must fail closed and reset to offset 0.
        let conflictDecision = AppUpdateDownloadRangePlanner.planResponse(
            statusCode: 206,
            requestedOffset: 1_024,
            contentRangeHeader: "bytes 1024-4095/4096",
            expectedTotalBytes: 4_096,
            cachedETag: "\"etag-v1\"",
            responseETag: "\"etag-v2\""
        )
        XCTAssertEqual(conflictDecision, .resetPartialAndRetrySameOrigin)
        XCTAssertEqual(
            AppUpdateDownloadRangePlanner.planPartialFileWrite(
                decision: conflictDecision,
                actualPartialBytes: 1_024
            ),
            .cancelAndDiscardPartial
        )
        // Weak ETags (W/) are ignored by strong-ETag normalization.
        XCTAssertNil(AppUpdateDownloadRangePlanner.normalizedStrongETag("W/\"etag-v1\""))
        XCTAssertNil(AppUpdateDownloadRangePlanner.normalizedStrongETag("w/\"etag-v1\""))
        XCTAssertEqual(AppUpdateDownloadRangePlanner.normalizedStrongETag(" \"etag-v1\" "), "\"etag-v1\"")

        // Metadata sidecar persistence and clean removal of both .part and .part.meta.json.
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNestRangeMetaTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let partURL = tempDir.appendingPathComponent("pkg.part")
        try Data("partial".utf8).write(to: partURL)
        AppUpdateDownloadRangePlanner.savePartialMetadata(mirrorMeta, for: partURL)
        XCTAssertEqual(AppUpdateDownloadRangePlanner.loadPartialMetadata(for: partURL), mirrorMeta)

        AppUpdateDownloadRangePlanner.removePartialFiles(at: partURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: partURL.path))
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: AppUpdateDownloadRangePlanner.metadataURL(for: partURL).path
            )
        )
    }

    private func assertInvalidPackage(
        assets: [[String: Any]],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertThrowsError(
            try GitHubReleaseParser.parse(
                data: releaseData(tag: "v0.4.1", assets: assets),
                owner: "n9896027",
                repository: "CleanNest"
            ),
            file: file,
            line: line
        ) { error in
            XCTAssertEqual(error as? GitHubReleaseParsingError, .invalidInstallerPackage, file: file, line: line)
        }
    }

    private func validAsset() -> [String: Any] {
        [
            "name": "CleanNest-0.4.1-51.pkg",
            "state": "uploaded",
            "size": 1_024,
            "digest": "sha256:\(String(repeating: "a", count: 64))",
            "browser_download_url": "https://github.com/n9896027/CleanNest/releases/download/v0.4.1/CleanNest-0.4.1-51.pkg"
        ]
    }

    private func releaseData(
        tag: String,
        draft: Bool = false,
        prerelease: Bool = false,
        htmlURL: String = "https://github.com/n9896027/CleanNest/releases/tag/v0.4.1",
        assets: [[String: Any]]? = nil
    ) -> Data {
        var response: [String: Any] = [
            "tag_name": tag,
            "name": "CleanNest \(tag)",
            "body": "A safe update.",
            "html_url": htmlURL,
            "draft": draft,
            "prerelease": prerelease,
            "published_at": "2026-08-23T12:00:00Z"
        ]
        if let assets { response["assets"] = assets }
        // Fixtures are constructed entirely from valid JSON values above.
        return try! JSONSerialization.data(withJSONObject: response)
    }
}

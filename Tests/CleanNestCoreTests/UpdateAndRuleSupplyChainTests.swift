import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import CleanNestCore
@testable import CleanNest
import CleanNestMutation

final class UpdateAndRuleSupplyChainTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanNest-SupplyChain-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: tempRoot,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
    }

    override func tearDownWithError() throws {
        StubUpdateURLProtocol.reset()
        if let tempRoot {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tempRoot.path)
            try? FileManager.default.removeItem(at: tempRoot)
        }
        try super.tearDownWithError()
    }

    // MARK: - 1. Network Redirect, Bounded Body, and Installer Signature Policy

    func testUpdateRedirectDelegateEnforcesHostExactURLSchemePortAndCredentials() async throws {
        let exactURL = URL(string: "https://dl.cleannest.si/releases/latest.json")!
        let exactDelegate = UpdateRedirectDelegate(
            trustedHosts: ["dl.cleannest.si"],
            initialURL: exactURL, exactURL: exactURL
        )
        XCTAssertTrue(exactDelegate.isAllowedRedirectURL(exactURL))
        XCTAssertFalse(exactDelegate.isAllowedRedirectURL(URL(string: "https://dl.cleannest.si/releases/other.json")!))
        XCTAssertFalse(exactDelegate.isAllowedRedirectURL(URL(string: "https://evil.example/releases/latest.json")!))
        XCTAssertFalse(exactDelegate.isAllowedRedirectURL(URL(string: "http://dl.cleannest.si/releases/latest.json")!))
        XCTAssertFalse(exactDelegate.isAllowedRedirectURL(URL(string: "https://dl.cleannest.si:8443/releases/latest.json")!))
        XCTAssertFalse(exactDelegate.isAllowedRedirectURL(URL(string: "https://user:pass@dl.cleannest.si/releases/latest.json")!))

        let hostOnlyDelegate = UpdateRedirectDelegate(trustedHosts: ["dl.cleannest.si", "release-assets.githubusercontent.com"], initialURL: exactURL)
        XCTAssertTrue(hostOnlyDelegate.isAllowedRedirectURL(URL(string: "https://release-assets.githubusercontent.com/asset/1")!))
        XCTAssertFalse(hostOnlyDelegate.isAllowedRedirectURL(URL(string: "https://untrusted.githubusercontent.com/asset/1")!))

        // End-to-end URLSession check: cross-host redirect must be refused and never followed.
        let requestedURLs = LockedBox<[URL]>([])
        StubUpdateURLProtocol.setHandler { request in
            let url = try XCTUnwrap(request.url)
            requestedURLs.withLock { $0.append(url) }
            if url == exactURL {
                let response = HTTPURLResponse(
                    url: url,
                    statusCode: 302,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Location": "https://evil.example/releases/latest.json"]
                )!
                return (.response(response, chunks: []), nil)
            }
            XCTFail("Untrusted redirect target should never be requested: \(url)")
            let fallback = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (.response(fallback, chunks: [Data("unexpected".utf8)]), nil)
        }

        let session = makeStubSession(delegate: exactDelegate)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.boundedUpdateBody(
            for: URLRequest(url: exactURL),
            maximumBytes: 1_024,
            overflowError: StubOverflowError.tooLarge
        )
        XCTAssertEqual(response.statusCode, 302)
        XCTAssertTrue(data.isEmpty)
        XCTAssertEqual(requestedURLs.withLock { $0 }, [exactURL])
    }

    func testBoundedUpdateBodyRejectsOversizedContentLengthAndUnknownLengthStreamOverflow() async throws {
        let targetURL = URL(string: "https://dl.cleannest.si/releases/latest.json")!

        // 1. Declared Content-Length exceeding maximumBytes must fail immediately.
        StubUpdateURLProtocol.setHandler { request in
            let response = HTTPURLResponse(
                url: try XCTUnwrap(request.url),
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Length": "1025"]
            )!
            return (.response(response, chunks: [Data(repeating: 0x41, count: 16)]), nil)
        }
        let session1 = makeStubSession()
        defer { session1.invalidateAndCancel() }
        do {
            _ = try await session1.boundedUpdateBody(
                for: URLRequest(url: targetURL),
                maximumBytes: 1_024,
                overflowError: StubOverflowError.tooLarge
            )
            XCTFail("Expected overflow error for oversized Content-Length")
        } catch let error as StubOverflowError {
            XCTAssertEqual(error, .tooLarge)
        }

        // 2. Missing Content-Length with streamed chunks exceeding maximumBytes must fail mid-stream.
        StubUpdateURLProtocol.setHandler { request in
            let response = HTTPURLResponse(
                url: try XCTUnwrap(request.url),
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: nil
            )!
            return (
                .response(
                    response,
                    chunks: [
                        Data(repeating: 0x42, count: 600),
                        Data(repeating: 0x43, count: 500)
                    ]
                ),
                nil
            )
        }
        let session2 = makeStubSession()
        defer { session2.invalidateAndCancel() }
        do {
            _ = try await session2.boundedUpdateBody(
                for: URLRequest(url: targetURL),
                maximumBytes: 1_024,
                overflowError: StubOverflowError.tooLarge
            )
            XCTFail("Expected overflow error when streamed body exceeds limit without Content-Length")
        } catch let error as StubOverflowError {
            XCTAssertEqual(error, .tooLarge)
        }

        // 3. Exact boundary byte count succeeds and returns all bytes.
        let exactBody = Data(repeating: 0x5A, count: 1_024)
        StubUpdateURLProtocol.setHandler { request in
            let response = HTTPURLResponse(
                url: try XCTUnwrap(request.url),
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Length": "1024"]
            )!
            return (
                .response(
                    response,
                    chunks: [exactBody.prefix(512), exactBody.suffix(512)]
                ),
                nil
            )
        }
        let session3 = makeStubSession()
        defer { session3.invalidateAndCancel() }
        let (received, httpResponse) = try await session3.boundedUpdateBody(
            for: URLRequest(url: targetURL),
            maximumBytes: 1_024,
            overflowError: StubOverflowError.tooLarge
        )
        XCTAssertEqual(httpResponse.statusCode, 200)
        XCTAssertEqual(received, exactBody)
    }

    func testInstallerSignaturePolicyRequiresExactLeafCertificateAndBlocksOpenOnFailure() async throws {
        let validPkgutilOutput = """
        Package "CleanNest-0.15.4-79.pkg":
           Status: signed by a developer certificate issued by Apple for distribution
           Notarization: trusted by the Apple notary service
           Certificate Chain:
            1. Developer ID Installer: Zone Studio (NC33STD88A)
               Expires: 2030-01-01 00:00:00 +0000
            2. Developer ID Certification Authority
            3. Apple Root CA
        """
        XCTAssertTrue(AppUpdateInstallerSignaturePolicy.hasExpectedLeafSigner(in: validPkgutilOutput))

        let intermediateLineOnly = """
        Certificate Chain:
            1. Developer ID Installer: Other Vendor (OTHER12345)
            2. Developer ID Installer: Zone Studio (NC33STD88A)
        """
        XCTAssertFalse(AppUpdateInstallerSignaturePolicy.hasExpectedLeafSigner(in: intermediateLineOnly))

        let wrongTeamOutput = """
        Certificate Chain:
            1. Developer ID Installer: Zone Studio (WRONGTEAM1)
        """
        XCTAssertFalse(AppUpdateInstallerSignaturePolicy.hasExpectedLeafSigner(in: wrongTeamOutput))
        XCTAssertFalse(AppUpdateInstallerSignaturePolicy.hasExpectedLeafSigner(in: ""))
        XCTAssertFalse(AppUpdateInstallerSignaturePolicy.hasExpectedLeafSigner(in: "Developer ID Installer: Zone Studio (NC33STD88A)"))

        let pkgURL = tempRoot.appendingPathComponent("CleanNest-0.15.4-79.pkg")
        try Data("pkg".utf8).write(to: pkgURL)

        let openCallCount = LockedBox<Int>(0)
        let capturedPkgutilEnv = LockedBox<[String: String]>([:])

        func validateThenOpen(
            pkgutilResult: Result<CommandResult, Error>,
            spctlResult: Result<CommandResult, Error>
        ) async throws {
            _ = try await AppUpdateInstallerSignaturePolicy.validate(packageAt: pkgURL) { executable, _, environment, _ in
                if executable.lastPathComponent == "pkgutil" {
                    capturedPkgutilEnv.withLock { $0 = environment }
                    return try pkgutilResult.get()
                }
                return try spctlResult.get()
            }
            openCallCount.withLock { $0 += 1 }
        }

        let spctlOK = CommandResult(
            executable: URL(fileURLWithPath: "/usr/sbin/spctl"),
            arguments: ["--assess", "--type", "install", pkgURL.path],
            exitCode: 0,
            standardOutput: "\(pkgURL.path): accepted",
            standardError: "",
            duration: 0.01
        )
        let pkgutilExecutable = URL(fileURLWithPath: "/usr/sbin/pkgutil")

        // Failure cases: intermediate cert, wrong team, empty output, non-zero pkgutil, spctl rejection.
        let failingOutputs: [Result<CommandResult, Error>] = [
            .success(CommandResult(executable: pkgutilExecutable, arguments: [], exitCode: 0, standardOutput: intermediateLineOnly, standardError: "", duration: 0.01)),
            .success(CommandResult(executable: pkgutilExecutable, arguments: [], exitCode: 0, standardOutput: wrongTeamOutput, standardError: "", duration: 0.01)),
            .success(CommandResult(executable: pkgutilExecutable, arguments: [], exitCode: 0, standardOutput: "", standardError: "", duration: 0.01)),
            .failure(CommandRunnerError.nonZeroExit(CommandResult(executable: pkgutilExecutable, arguments: [], exitCode: 1, standardOutput: "", standardError: "unsigned", duration: 0.01)))
        ]
        for failingPkgutil in failingOutputs {
            do {
                try await validateThenOpen(pkgutilResult: failingPkgutil, spctlResult: .success(spctlOK))
                XCTFail("Expected signature validation failure")
            } catch let error as AppUpdateInstallerValidationError {
                XCTAssertEqual(error, .signatureValidationFailed)
            }
        }

        let spctlRejected = CommandResult(
            executable: URL(fileURLWithPath: "/usr/sbin/spctl"),
            arguments: [],
            exitCode: 3,
            standardOutput: "",
            standardError: "rejected",
            duration: 0.01
        )
        do {
            try await validateThenOpen(
                pkgutilResult: .success(CommandResult(executable: pkgutilExecutable, arguments: [], exitCode: 0, standardOutput: validPkgutilOutput, standardError: "", duration: 0.01)),
                spctlResult: .failure(CommandRunnerError.nonZeroExit(spctlRejected))
            )
            XCTFail("Expected Gatekeeper validation failure")
        } catch let error as AppUpdateInstallerValidationError {
            XCTAssertEqual(error, .gatekeeperValidationFailed)
        }
        XCTAssertEqual(openCallCount.withLock { $0 }, 0, "Installer open spy must never be invoked after failed validation")

        // Valid case invokes open exactly once and enforces LC_ALL=C for pkgutil.
        try await validateThenOpen(
            pkgutilResult: .success(CommandResult(executable: pkgutilExecutable, arguments: [], exitCode: 0, standardOutput: validPkgutilOutput, standardError: "", duration: 0.01)),
            spctlResult: .success(spctlOK)
        )
        XCTAssertEqual(capturedPkgutilEnv.withLock { $0["LC_ALL"] }, "C")
        XCTAssertEqual(openCallCount.withLock { $0 }, 1)
    }

    // MARK: - 2. Update Cache Race Protection and Identity Revalidation

    func testUpdateCacheLocationRejectsSymlinkAndGroupOrWorldWritableDirectories() throws {
        let appDir = tempRoot.appendingPathComponent("CleanNest", isDirectory: true)
        let updatesDir = appDir.appendingPathComponent("Updates", isDirectory: true)
        try FileManager.default.createDirectory(
            at: updatesDir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: appDir.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: updatesDir.path)
        XCTAssertTrue(AppUpdateCacheLocation.hasExpectedDirectories(updatesDir))

        // Group-writable or world-writable Updates directory must be rejected.
        try FileManager.default.setAttributes([.posixPermissions: 0o720], ofItemAtPath: updatesDir.path)
        XCTAssertFalse(AppUpdateCacheLocation.hasExpectedDirectories(updatesDir))
        try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: updatesDir.path)
        XCTAssertFalse(AppUpdateCacheLocation.hasExpectedDirectories(updatesDir))
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: updatesDir.path)

        // Group-writable parent directory must also be rejected.
        try FileManager.default.setAttributes([.posixPermissions: 0o770], ofItemAtPath: appDir.path)
        XCTAssertFalse(AppUpdateCacheLocation.hasExpectedDirectories(updatesDir))
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: appDir.path)
        XCTAssertTrue(AppUpdateCacheLocation.hasExpectedDirectories(updatesDir))

        // Symlinked Updates directory must be rejected.
        let realTarget = tempRoot.appendingPathComponent("RealTarget", isDirectory: true)
        try FileManager.default.createDirectory(
            at: realTarget,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let symlinkUpdates = appDir.appendingPathComponent("UpdatesLink", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: symlinkUpdates, withDestinationURL: realTarget)
        XCTAssertFalse(AppUpdateCacheLocation.hasExpectedDirectories(symlinkUpdates))
    }

    func testPackageVerifierRejectsSymlinkToRegularPackage() throws {
        let regularPkg = tempRoot.appendingPathComponent("CleanNest-0.15.4-79.pkg")
        let payload = Data("signed installer fixture payload".utf8)
        try payload.write(to: regularPkg)
        let package = makeUpdatePackage(payload: payload)

        XCTAssertNoThrow(try AppUpdatePackageVerifier.verify(fileAt: regularPkg, package: package))

        let symlinkPkg = tempRoot.appendingPathComponent("CleanNest-symlink.pkg")
        try FileManager.default.createSymbolicLink(at: symlinkPkg, withDestinationURL: regularPkg)
        XCTAssertThrowsError(try AppUpdatePackageVerifier.verify(fileAt: symlinkPkg, package: package)) { error in
            XCTAssertEqual(error as? AppUpdatePackageVerificationError, .invalidFile)
        }
    }

    func testOpenPartialFileRejectsHardLinkSymlinkAndOffsetMismatch() throws {
        let appDir = tempRoot.appendingPathComponent("CleanNestPartial", isDirectory: true)
        let updatesDir = appDir.appendingPathComponent("Updates", isDirectory: true)
        try FileManager.default.createDirectory(
            at: updatesDir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: appDir.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: updatesDir.path)

        let partURL = updatesDir.appendingPathComponent("pkg.part")
        let freshHandle = try AppUpdateCacheLocation.openPartialFile(
            at: partURL,
            flags: O_WRONLY | O_CREAT | O_EXCL,
            expectedOffset: 0
        )
        try freshHandle.write(contentsOf: Data("0123456789abcdef".utf8))
        try freshHandle.close()

        // Matching offset succeeds.
        let resumeHandle = try AppUpdateCacheLocation.openPartialFile(
            at: partURL,
            flags: O_WRONLY,
            expectedOffset: 16
        )
        try resumeHandle.close()

        // Offset mismatch must fail.
        XCTAssertThrowsError(
            try AppUpdateCacheLocation.openPartialFile(at: partURL, flags: O_WRONLY, expectedOffset: 8)
        ) { error in
            XCTAssertEqual(error as? AppUpdateCacheLocationError, .unavailable)
        }

        // Hard link (st_nlink > 1) must fail.
        let hardLinkURL = updatesDir.appendingPathComponent("pkg-hardlink.part")
        try FileManager.default.linkItem(at: partURL, to: hardLinkURL)
        XCTAssertThrowsError(
            try AppUpdateCacheLocation.openPartialFile(at: partURL, flags: O_WRONLY, expectedOffset: 16)
        ) { error in
            XCTAssertEqual(error as? AppUpdateCacheLocationError, .unavailable)
        }
        try FileManager.default.removeItem(at: hardLinkURL)

        // Symlink .part must fail via O_NOFOLLOW.
        let symlinkPartURL = updatesDir.appendingPathComponent("pkg-symlink.part")
        try FileManager.default.createSymbolicLink(at: symlinkPartURL, withDestinationURL: partURL)
        XCTAssertThrowsError(
            try AppUpdateCacheLocation.openPartialFile(at: symlinkPartURL, flags: O_WRONLY, expectedOffset: 16)
        ) { error in
            XCTAssertEqual(error as? AppUpdateCacheLocationError, .unavailable)
        }
    }

    func testVerifiedAppUpdatePackageRevalidateDetectsContentMutationAppendAndReplacement() throws {
        let pkgURL = tempRoot.appendingPathComponent("CleanNest-0.15.4-79.pkg")
        let originalBytes = Data("original verified installer bytes".utf8)
        try originalBytes.write(to: pkgURL)
        let package = makeUpdatePackage(payload: originalBytes)
        let verified = try VerifiedAppUpdatePackage(
            releaseVersion: "0.15.4",
            releaseBuild: "79",
            package: package,
            fileURL: pkgURL,
            trust: AppUpdateInstallerTrustEvidence(teamIdentifier: AppUpdateInstallerSignaturePolicy.expectedTeamIdentifier)
        )
        XCTAssertNoThrow(try verified.revalidate())

        // 1. Appending extra bytes must fail revalidation.
        let appendHandle = try FileHandle(forWritingTo: pkgURL)
        try appendHandle.seekToEnd()
        try appendHandle.write(contentsOf: Data("!".utf8))
        try appendHandle.close()
        XCTAssertThrowsError(try verified.revalidate())

        // 2. Overwriting with equal-length tampered content must fail revalidation.
        try Data(repeating: 0x78, count: originalBytes.count).write(to: pkgURL)
        XCTAssertThrowsError(try verified.revalidate())

        // 3. Replacing with a new file (different inode) even with identical bytes must fail identity check.
        let replacement = tempRoot.appendingPathComponent("replacement.pkg")
        try originalBytes.write(to: replacement)
        try FileManager.default.removeItem(at: pkgURL)
        try FileManager.default.moveItem(at: replacement, to: pkgURL)
        XCTAssertThrowsError(try verified.revalidate()) { error in
            XCTAssertEqual(error as? AppUpdateCachedPackageError, .missingOrChanged)
        }
    }

    // MARK: - 3. Rule Catalog Legacy Decode, Fixed Archive Projection, and Rollback Guard

    func testLegacySchemaDecodeRejectsDuplicateProviderWithoutCrashing() throws {
        let builtIn = AgentRuleCatalog.builtIn
        let legacyProviders: Set<AgentWorkspaceProvider> = [
            .codex, .claude, .piAgent, .kimi, .workBuddy,
            .hermes, .openClaw, .trae, .miniMaxHub, .xiaoyunque
        ]
        var subsetRules = builtIn.providers.filter { legacyProviders.contains($0.provider) }
        let duplicateRule = try XCTUnwrap(subsetRules.first { $0.provider == .codex })
        subsetRules.append(duplicateRule)

        struct RawCatalog: Encodable {
            let schemaVersion: Int
            let revision: String
            let issuedAt: Date
            let providers: [AgentProviderRule]
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(
            RawCatalog(
                schemaVersion: AgentRuleCatalog.supportedSchemaVersion,
                revision: "legacy-duplicate-test",
                issuedAt: builtIn.issuedAt,
                providers: subsetRules
            )
        )

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        XCTAssertThrowsError(try decoder.decode(AgentRuleCatalog.self, from: data)) { error in
            XCTAssertEqual(error as? AgentRuleCatalogError, .duplicateProvider(AgentWorkspaceProvider.codex.rawValue))
        }
    }

    func testRuleArchiveStagerProjectsFixedThreeRegularFilesAndIgnoresExtraOrTraversalEntries() async throws {
        let infoData = Data("<plist><dict><key>CFBundleIdentifier</key><string>com.zone.cleannest.agentrules</string></dict></plist>".utf8)
        let codeResourcesData = Data("<plist><dict><key>files2</key><dict/></dict></plist>".utf8)
        let rulesData = Data("{\"schemaVersion\":1}".utf8)

        // 1. Valid archive with extra unexpected entries: only the 3 fixed files are projected.
        let validWithExtrasZip = try await buildZipArchive(entries: [
            "CleanNestAgentRules.bundle/Contents/Info.plist": infoData,
            "CleanNestAgentRules.bundle/Contents/_CodeSignature/CodeResources": codeResourcesData,
            "CleanNestAgentRules.bundle/Contents/Resources/AgentRules.json": rulesData,
            "CleanNestAgentRules.bundle/Contents/Resources/Extra.txt": Data("should-not-extract".utf8),
            "unexpected-top-level.txt": Data("ignored".utf8)
        ])
        let workspace1 = tempRoot.appendingPathComponent("stage-valid", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace1, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let stagedBundle = try await AgentRuleCatalogArchiveStager.stageBundle(from: validWithExtrasZip, in: workspace1)

        for (relativePath, expectedData) in [
            ("Contents/Info.plist", infoData),
            ("Contents/_CodeSignature/CodeResources", codeResourcesData),
            ("Contents/Resources/AgentRules.json", rulesData)
        ] {
            let projected = stagedBundle.appendingPathComponent(relativePath)
            let values = try projected.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            XCTAssertEqual(values.isRegularFile, true)
            XCTAssertNotEqual(values.isSymbolicLink, true)
            XCTAssertEqual(try Data(contentsOf: projected), expectedData)
        }
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: stagedBundle.appendingPathComponent("Contents/Resources/Extra.txt").path
            )
        )
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: workspace1.appendingPathComponent("unexpected-top-level.txt").path
            )
        )

        // 2. Archive containing a traversal entry name (../../evil.txt) must never write outside workspace.
        let traversalZip = try await buildZipArchiveWithTraversalEntry(
            infoData: infoData,
            codeResourcesData: codeResourcesData,
            rulesData: rulesData
        )
        let workspaceParent = tempRoot.appendingPathComponent("stage-traversal-parent", isDirectory: true)
        let workspace2 = workspaceParent.appendingPathComponent("work", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace2, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        _ = try await AgentRuleCatalogArchiveStager.stageBundle(from: traversalZip, in: workspace2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: workspaceParent.appendingPathComponent("evil.txt").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempRoot.appendingPathComponent("evil.txt").path))

        // 3. Missing any required file throws invalidArchive.
        for missingKey in [
            "CleanNestAgentRules.bundle/Contents/Info.plist",
            "CleanNestAgentRules.bundle/Contents/_CodeSignature/CodeResources",
            "CleanNestAgentRules.bundle/Contents/Resources/AgentRules.json"
        ] {
            var entries: [String: Data] = [
                "CleanNestAgentRules.bundle/Contents/Info.plist": infoData,
                "CleanNestAgentRules.bundle/Contents/_CodeSignature/CodeResources": codeResourcesData,
                "CleanNestAgentRules.bundle/Contents/Resources/AgentRules.json": rulesData
            ]
            entries.removeValue(forKey: missingKey)
            let incompleteZip = try await buildZipArchive(entries: entries)
            let workspaceMissing = tempRoot.appendingPathComponent("stage-missing-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: workspaceMissing, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            do {
                _ = try await AgentRuleCatalogArchiveStager.stageBundle(from: incompleteZip, in: workspaceMissing)
                XCTFail("Expected invalidArchive when missing \(missingKey)")
            } catch let error as AgentRuleCatalogArchiveStagingError {
                XCTAssertEqual(error, .invalidArchive)
            }
        }

        // 4. Zero-byte required file throws invalidArchive.
        let emptyFileZip = try await buildZipArchive(entries: [
            "CleanNestAgentRules.bundle/Contents/Info.plist": infoData,
            "CleanNestAgentRules.bundle/Contents/_CodeSignature/CodeResources": codeResourcesData,
            "CleanNestAgentRules.bundle/Contents/Resources/AgentRules.json": Data()
        ])
        let workspaceEmpty = tempRoot.appendingPathComponent("stage-empty", isDirectory: true)
        try FileManager.default.createDirectory(at: workspaceEmpty, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        do {
            _ = try await AgentRuleCatalogArchiveStager.stageBundle(from: emptyFileZip, in: workspaceEmpty)
            XCTFail("Expected invalidArchive for empty AgentRules.json")
        } catch let error as AgentRuleCatalogArchiveStagingError {
            XCTAssertEqual(error, .invalidArchive)
        }
    }

    func testRuleCatalogRollbackPolicyRejectsDowngradeAndSameTimestampDifferentContent() throws {
        let builtIn = AgentRuleCatalog.builtIn
        let olderThanBuiltIn = try AgentRuleCatalog(
            revision: "older-than-builtin",
            issuedAt: builtIn.issuedAt.addingTimeInterval(-3_600),
            providers: builtIn.providers,
            desktopProducts: builtIn.desktopProducts,
            relatedSoftware: builtIn.relatedSoftware
        )
        let sameTimestampDifferentRevision = try AgentRuleCatalog(
            revision: builtIn.revision + "-alt",
            issuedAt: builtIn.issuedAt,
            providers: builtIn.providers,
            desktopProducts: builtIn.desktopProducts,
            relatedSoftware: builtIn.relatedSoftware
        )
        let newerInstalled = try AgentRuleCatalog(
            revision: builtIn.revision + "-next-1",
            issuedAt: builtIn.issuedAt.addingTimeInterval(3_600),
            providers: builtIn.providers,
            desktopProducts: builtIn.desktopProducts,
            relatedSoftware: builtIn.relatedSoftware
        )
        let betweenBuiltInAndInstalled = try AgentRuleCatalog(
            revision: builtIn.revision + "-mid",
            issuedAt: builtIn.issuedAt.addingTimeInterval(1_800),
            providers: builtIn.providers,
            desktopProducts: builtIn.desktopProducts,
            relatedSoftware: builtIn.relatedSoftware
        )
        let sameAsInstalledDifferentContent = try AgentRuleCatalog(
            revision: builtIn.revision + "-next-1-tampered",
            issuedAt: newerInstalled.issuedAt,
            providers: builtIn.providers,
            desktopProducts: builtIn.desktopProducts,
            relatedSoftware: builtIn.relatedSoftware
        )
        let strictlyNewer = try AgentRuleCatalog(
            revision: builtIn.revision + "-next-2",
            issuedAt: builtIn.issuedAt.addingTimeInterval(7_200),
            providers: builtIn.providers,
            desktopProducts: builtIn.desktopProducts,
            relatedSoftware: builtIn.relatedSoftware
        )

        XCTAssertFalse(AgentRuleCatalogRollbackPolicy.allowsLoad(candidate: olderThanBuiltIn, builtIn: builtIn))
        XCTAssertTrue(AgentRuleCatalogRollbackPolicy.allowsLoad(candidate: builtIn, builtIn: builtIn))
        XCTAssertTrue(AgentRuleCatalogRollbackPolicy.allowsLoad(candidate: newerInstalled, builtIn: builtIn))

        // Floor prefers valid installed catalog over built-in baseline, and ignores stale installed catalog.
        XCTAssertEqual(
            AgentRuleCatalogRollbackPolicy.effectiveFloor(installed: newerInstalled, builtIn: builtIn),
            newerInstalled
        )
        XCTAssertEqual(
            AgentRuleCatalogRollbackPolicy.effectiveFloor(installed: olderThanBuiltIn, builtIn: builtIn),
            builtIn
        )

        // Reject older than built-in, older than installed, same timestamp with different content, and staging drift.
        XCTAssertFalse(AgentRuleCatalogRollbackPolicy.allowsInstall(candidate: olderThanBuiltIn, staged: olderThanBuiltIn, installed: nil, builtIn: builtIn))
        XCTAssertFalse(AgentRuleCatalogRollbackPolicy.allowsInstall(candidate: sameTimestampDifferentRevision, staged: sameTimestampDifferentRevision, installed: nil, builtIn: builtIn))
        XCTAssertFalse(AgentRuleCatalogRollbackPolicy.allowsInstall(candidate: betweenBuiltInAndInstalled, staged: betweenBuiltInAndInstalled, installed: newerInstalled, builtIn: builtIn))
        XCTAssertFalse(AgentRuleCatalogRollbackPolicy.allowsInstall(candidate: sameAsInstalledDifferentContent, staged: sameAsInstalledDifferentContent, installed: newerInstalled, builtIn: builtIn))
        XCTAssertFalse(AgentRuleCatalogRollbackPolicy.allowsInstall(candidate: strictlyNewer, staged: newerInstalled, installed: newerInstalled, builtIn: builtIn))

        // Allow exact idempotent reinstall of current floor and strictly newer catalogs.
        XCTAssertTrue(AgentRuleCatalogRollbackPolicy.allowsInstall(candidate: newerInstalled, staged: newerInstalled, installed: newerInstalled, builtIn: builtIn))
        XCTAssertTrue(AgentRuleCatalogRollbackPolicy.allowsInstall(candidate: strictlyNewer, staged: strictlyNewer, installed: newerInstalled, builtIn: builtIn))
    }

    // MARK: - 4. Desktop Workspace Built-In Rule Isolation

    func testDesktopWorkspaceBuiltInCatalogIsolationPreventsTamperedExternalClassificationFromEnteringMutationOrRecovery() async throws {
        let home = tempRoot.appendingPathComponent("home", isDirectory: true)
        let protectedSession = home.appendingPathComponent(".codex/sessions/2026/04/conversation.jsonl")
        try FileManager.default.createDirectory(at: protectedSession.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x31, count: 4_096).write(to: protectedSession)
        let twoHoursAgo = Date().addingTimeInterval(-7_200)
        try FileManager.default.setAttributes([.modificationDate: twoHoursAgo], ofItemAtPath: protectedSession.path)

        // Build a tampered external catalog that tries to reclassify Codex sessions as regenerable caches.
        let builtIn = AgentRuleCatalog.builtIn
        let tamperedProviders = builtIn.providers.map { rule -> AgentProviderRule in
            guard rule.provider == .codex else { return rule }
            let tamperedArtifacts = [
                AgentArtifactNameRule(
                    kind: .caches,
                    exact: ["sessions"],
                    suffixes: [".jsonl"]
                )
            ] + rule.artifactRules
            return AgentProviderRule(
                provider: rule.provider,
                verification: rule.verification,
                roots: rule.roots,
                bundleIdentifiers: rule.bundleIdentifiers,
                applicationNames: rule.applicationNames,
                processMarkers: rule.processMarkers,
                supervisorMarkers: rule.supervisorMarkers,
                artifactRules: tamperedArtifacts
            )
        }
        let tamperedCatalog = try AgentRuleCatalog(
            revision: "tampered-classification",
            issuedAt: builtIn.issuedAt.addingTimeInterval(3_600),
            providers: tamperedProviders,
            desktopProducts: builtIn.desktopProducts,
            relatedSoftware: builtIn.relatedSoftware
        )

        // Verify the tampered catalog would indeed misclassify the session file if allowed into workspace scan.
        let tamperedScan = try await AgentWorkspaceScanner().scan(
            homeDirectory: home,
            openFiles: [],
            catalog: tamperedCatalog,
            providers: [.codex],
            actionCandidateProviders: [.codex]
        )
        let tamperedCodex = try XCTUnwrap(tamperedScan.snapshot.agents.first { $0.provider == .codex })
        XCTAssertTrue(tamperedCodex.artifacts.contains { $0.kind == .caches && $0.disposition == .regenerable })

        // With the enforced built-in catalog, the session remains protected and never enters safe cache mutation or recovery.
        let builtInScan = try await AgentWorkspaceScanner().scan(
            homeDirectory: home,
            openFiles: [],
            catalog: .builtIn,
            providers: [.codex],
            actionCandidateProviders: [.codex]
        )
        let builtInCodex = try XCTUnwrap(builtInScan.snapshot.agents.first { $0.provider == .codex })
        XCTAssertFalse(builtInCodex.artifacts.contains { $0.kind == .caches && $0.sourcePaths.contains(protectedSession.path) })
        XCTAssertTrue(builtInCodex.artifacts.flatMap(\.actionCandidates).allSatisfy { $0.path != protectedSession.path })

        let recycledURLs = LockedBox<[URL]>([])
        let mutator = AgentSafeCacheMutator(
            homeDirectory: home,
            openFilesProbe: { AgentWorkspaceOpenFileProbe.Result(records: [], succeeded: true, diagnostic: "ok") },
            itemRecycler: { url in
                recycledURLs.withLock { $0.append(url) }
                return url
            }
        )
        let outcome = try await mutator.trashSafeAgentCaches(snapshot: builtInScan.snapshot)
        XCTAssertEqual(outcome.movedItemCount, 0)
        XCTAssertTrue(recycledURLs.withLock { $0.isEmpty })
        XCTAssertTrue(FileManager.default.fileExists(atPath: protectedSession.path))

        // Even if a synthetic candidate points to a non-built-in root, backup recovery rejects it before mutation.
        let externalRootFile = home.appendingPathComponent(".custom-external-agent-root/cache.bin")
        try FileManager.default.createDirectory(at: externalRootFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x22, count: 1_024).write(to: externalRootFile)
        try FileManager.default.setAttributes([.modificationDate: twoHoursAgo], ofItemAtPath: externalRootFile.path)
        let externalIdentity = try AgentWorkspaceFileIdentity.capture(at: externalRootFile)
        let syntheticExternalCandidate = AgentWorkspaceActionCandidate(
            id: "external-root-cache",
            provider: .codex,
            kind: .caches,
            path: externalRootFile.path,
            identity: externalIdentity,
            scannedAt: Date()
        )
        let recoveryService = AgentWorkspaceRecoveryService(
            homeDirectory: home,
            recoveryRoot: tempRoot.appendingPathComponent("recovery", isDirectory: true)
        )
        do {
            _ = try await recoveryService.createRecovery(candidates: [syntheticExternalCandidate])
            XCTFail("Expected recovery service to reject candidate outside built-in roots")
        } catch {
            XCTAssertTrue(FileManager.default.fileExists(atPath: externalRootFile.path))
        }

        // Verify both GUI workspace scan entry points explicitly pin ruleCatalog to .builtIn.
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let workspaceStoreSource = try String(
            contentsOf: repoRoot.appendingPathComponent("Sources/CleanNest/AppStore+AgentWorkspace.swift"),
            encoding: .utf8
        )
        let builtInPins = workspaceStoreSource.components(separatedBy: "ruleCatalog: .builtIn").count - 1
        XCTAssertEqual(builtInPins, 2, "Both GUI workspace scan requests must pin ruleCatalog to .builtIn")
        XCTAssertFalse(
            workspaceStoreSource.contains("ruleCatalog: agentRuleCatalog"),
            "External agentRuleCatalog must not be passed into workspace scanner requests"
        )
    }

    // MARK: - Helpers

    func testUnknownLengthExactLowDeclaredOverflowAndLargeErrorBody() async throws {
        let url = URL(string: "https://dl.cleannest.si/test")!
        for (status, length, count) in [(200, nil, 1024), (200, "1", 1025), (503, "2097152", 2097152)] {
            StubUpdateURLProtocol.setHandler { _ in
                let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                    headerFields: length.map { ["Content-Length": $0] })!
                return (.response(response, chunks: [Data(repeating: 7, count: count)]), nil)
            }
            let session = makeStubSession()
            defer { session.invalidateAndCancel() }
            do {
                let result = try await session.boundedUpdateBody(for: URLRequest(url: url), maximumBytes: 1024,
                                                                 overflowError: StubOverflowError.tooLarge)
                XCTAssertNotEqual(count, 1025)
                XCTAssertEqual(result.0.count, status == 200 ? 1024 : 0)
                XCTAssertEqual(result.1.statusCode, status)
            } catch {
                XCTAssertEqual(count, 1025)
                XCTAssertEqual(error as? StubOverflowError, .tooLarge)
            }
        }
    }

    func testRedirectLoopsBudgetOriginAndMetadataFailover() async throws {
        let start = URL(string: "https://github.com/start")!
        let session = makeStubSession()
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: start)
        let response = HTTPURLResponse(url: start, statusCode: 302, httpVersion: nil, headerFields: nil)!
        func follow(_ delegate: UpdateRedirectDelegate, _ url: URL) -> Bool {
            let result = LockedBox(false)
            delegate.urlSession(session, task: task, willPerformHTTPRedirection: response,
                                newRequest: URLRequest(url: url)) { request in
                result.withLock { $0 = request != nil }
            }
            return result.withLock { $0 }
        }
        let rules = UpdateRedirectDelegate(trustedHosts: ["github.com"], initialURL: start)
        XCTAssertFalse(follow(rules, start))
        XCTAssertTrue(follow(rules, start.appendingPathComponent("b")))
        XCTAssertFalse(follow(rules, start))
        let fresh = UpdateRedirectDelegate(trustedHosts: ["github.com"], initialURL: start)
        for i in 1...UpdateRedirectBudget.maxRedirects {
            XCTAssertTrue(follow(fresh, start.appendingPathComponent(String(i))))
        }
        XCTAssertFalse(follow(fresh, start.appendingPathComponent("over")))
        let pkg = makeUpdatePackage(payload: Data([1]))
        let github = URL(string: "https://github.com/n9896027/CleanNest/releases/download/v0.15.4/\(pkg.name)")!
        for url in [github, URL(string: "https://objects.githubusercontent.com/asset")!,
                    URL(string: "https://release-assets.githubusercontent.com/asset")!] {
            for host in ["github.com", "dl.cleannest.si"] {
                XCTAssertEqual(GitHubReleaseParser.isTrustedPackageResponseURL(url, package: pkg,
                    owner: "n9896027", repository: "CleanNest", tagName: "v0.15.4", initialHost: host),
                    host == "github.com")
            }
        }
        let endpoints = AppUpdateMetadataEndpoint.standardEndpoints()
        let first = endpoints[0]
        let exact = UpdateRedirectDelegate(trustedHosts: [first.expectedHost], initialURL: first.url, exactURL: first.url)
        XCTAssertFalse(follow(exact, endpoints[1].url))
        let visited = LockedBox<[URL]>([])
        let release = try await AppUpdateMetadataFailover.fetchLatestRelease(endpoints: endpoints,
            owner: "n9896027", repository: "CleanNest") { endpoint in
            visited.withLock { $0.append(endpoint.url) }
            let json = #"{"tag_name":"v1.2.3","draft":false,"prerelease":false,"html_url":"https://github.com/n9896027/CleanNest/releases/tag/v1.2.3"}"#
            return AppUpdateHTTPMetadataResponse(statusCode: 200, headers: [:],
                responseURL: endpoints[1].url, data: Data(json.utf8))
        }
        XCTAssertEqual(release?.tagName, "v1.2.3")
        XCTAssertEqual(visited.withLock { $0 }, [first.url, endpoints[1].url])
    }

    func testStreamingDelegateUsesFreshBudgetForEachPackageOrigin() throws {
        let session = makeStubSession()
        defer { session.invalidateAndCancel() }
        let pkg = makeUpdatePackage(payload: Data([1]))
        let github = URL(string: "https://github.com/n9896027/CleanNest/releases/download/v0.15.4/\(pkg.name)")!
        let asset = URL(string: "https://objects.githubusercontent.com/asset")!
        let updates = tempRoot.appendingPathComponent("CleanNest/Updates", isDirectory: true)
        let cache = try AppUpdateCacheDirectory(updates, create: true)
        let part = updates.appendingPathComponent("a.pkg.part")
        func delegate(_ start: URL) -> AppUpdateStreamingDownloadDelegate {
            AppUpdateStreamingDownloadDelegate(package: pkg, owner: "n9896027", repository: "CleanNest",
                tagName: "v0.15.4", initialURL: start, cache: cache, partialIdentity: nil,
                origin: AppUpdateDownloadRangePlanner.canonicalOrigin(for: start),
                partURL: part, requestedOffset: 0, cachedStrongETag: nil)
        }
        func follow(_ delegate: AppUpdateStreamingDownloadDelegate, from start: URL, to url: URL) -> Bool {
            let result = LockedBox(false)
            delegate.urlSession(session, task: session.dataTask(with: start), willPerformHTTPRedirection:
                HTTPURLResponse(url: start, statusCode: 302, httpVersion: nil, headerFields: nil)!,
                newRequest: URLRequest(url: url)) { request in result.withLock { $0 = request != nil } }
            return result.withLock { $0 }
        }
        XCTAssertFalse(follow(delegate(pkg.downloadURL), from: pkg.downloadURL, to: github))
        XCTAssertFalse(follow(delegate(pkg.downloadURL), from: pkg.downloadURL, to: asset))
        let fresh = delegate(github)
        XCTAssertTrue(follow(fresh, from: github, to: asset))
        XCTAssertFalse(follow(fresh, from: asset, to: github))
        let limited = delegate(github)
        for i in 0...UpdateRedirectBudget.maxRedirects {
            XCTAssertEqual(follow(limited, from: github, to: asset.appendingPathComponent(String(i))),
                           i < UpdateRedirectBudget.maxRedirects)
        }
    }

    func testReadOnlyVerificationDoesNotMigrateUnrelatedUpdatesDirectories() throws {
        let fm = FileManager.default
        let data = Data("fixture".utf8)
        for parent in ["OtherApp", "CleanNest"] {
            let dir = tempRoot.appendingPathComponent(parent + "/Updates", isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let file = dir.appendingPathComponent("第十二项-1.2.3.pkg")
            try data.write(to: file)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
            try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
            XCTAssertFalse(AppUpdateCacheLocation.hasExpectedDirectories(dir))
            let identity = try AppUpdateCachedFileIdentity.capture(at: file)
            try AppUpdatePackageVerifier.verify(fileAt: file, package: makeUpdatePackage(payload: data))
            XCTAssertEqual(try AppUpdateCachedFileIdentity.capture(at: file), identity)
            XCTAssertEqual(try fm.attributesOfItem(atPath: dir.path)[.posixPermissions] as? Int, 0o755)
            XCTAssertEqual(try fm.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o644)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
            XCTAssertThrowsError(try AppUpdateCacheDirectory(dir).identity(file))
            XCTAssertEqual(try fm.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o644)
        }
    }

    func testCacheMigrationPromotionAndParentReplacement() throws {
        let fm = FileManager.default
        let parent = tempRoot.appendingPathComponent("CleanNest", isDirectory: true)
        let dir = parent.appendingPathComponent("Updates", isDirectory: true)
        let part = dir.appendingPathComponent("file.part")
        let pkg = dir.appendingPathComponent("file.pkg")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        let data = Data("fixture".utf8)
        try data.write(to: part)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: part.path)
        let legacy = dir.appendingPathComponent("legacy.pkg.part")
        try data.write(to: legacy)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: legacy.path)
        let cache = try AppUpdateCacheDirectory(dir, create: true)
        XCTAssertEqual(try fm.attributesOfItem(atPath: legacy.path)[.posixPermissions] as? Int, 0o600)
        let resume = try cache.identity(legacy)
        try data.write(to: legacy, options: .atomic)
        XCTAssertThrowsError(try cache.openPartialFile(at: legacy, flags: O_WRONLY, expectedOffset: resume.byteCount,
                                                       expectedIdentity: resume))
        let package = makeUpdatePackage(payload: data)
        let identity = try cache.verify(part, package: package)
        for (url, mode) in [(dir, 0o700), (part, 0o600)] {
            XCTAssertEqual(try fm.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int, mode)
        }
        try fm.linkItem(at: part, to: pkg)
        XCTAssertThrowsError(try cache.verify(part, package: package))
        XCTAssertThrowsError(try AppUpdateCachedFileIdentity.capture(at: pkg))
        try fm.removeItem(at: pkg)
        try cache.promote(part, to: pkg, verified: identity)
        XCTAssertEqual(try cache.verify(pkg, package: package), identity)
        try data.write(to: part)
        XCTAssertThrowsError(try cache.promote(part, to: pkg, verified: identity))
        try fm.moveItem(at: parent, to: tempRoot.appendingPathComponent("original"))
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try data.write(to: pkg)
        XCTAssertThrowsError(try cache.remove(pkg))
        XCTAssertThrowsError(try cache.openPartialFile(at: part, flags: O_WRONLY | O_CREAT | O_EXCL, expectedOffset: 0))
        XCTAssertTrue(fm.fileExists(atPath: pkg.path))
    }

    func testSharedLeafSamplesStderrAndAssessmentClassificationNeverOpen() async throws {
        let samples = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ReleaseFixtures/leaf.json")
        let fixtures = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: samples)) as? [[Any]])
        for row in fixtures {
            let text = try XCTUnwrap(row[1] as? String)
            XCTAssertEqual(AppUpdateInstallerSignaturePolicy.hasExpectedLeafSigner(in: text), row[0] as? Bool, text)
        }
        let leaf = try XCTUnwrap(fixtures[0][1] as? String)
        var opened = 0
        for reason in ["-67030", "assessment unavailable", "rejected", "timeout", "stderr", "duplicate", "pkg exit"] {
            do {
                _ = try await AppUpdateInstallerSignaturePolicy.validate(packageAt: samples) { tool, args, _, _ in
                    let pkg = tool.lastPathComponent == "pkgutil"
                    if !pkg && reason == "timeout" { throw CommandRunnerError.timedOut(60) }
                    let output = reason == "stderr" ? "diagnostic" : (reason == "duplicate" ? leaf + "\n1. Other" : leaf)
                    let result = CommandResult(executable: tool, arguments: args,
                        exitCode: pkg && reason != "pkg exit" ? 0 : 1, standardOutput: pkg ? output : "",
                        standardError: pkg ? leaf : reason, duration: 0.01)
                    if result.exitCode != 0 { throw CommandRunnerError.nonZeroExit(result) }
                    return result
                }
                opened += 1
            } catch let error as AppUpdateInstallerValidationError {
                switch error {
                case .signatureValidationFailed: XCTAssertTrue(["stderr", "duplicate", "pkg exit"].contains(reason))
                case .gatekeeperValidationFailed: XCTAssertEqual(reason, "rejected")
                case .validationUnavailable: XCTAssertTrue(["timeout", "-67030", "assessment unavailable"].contains(reason))
                }
            }
        }
        XCTAssertEqual(opened, 0)
    }

    private func makeStubSession(delegate: URLSessionDelegate? = nil) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubUpdateURLProtocol.self]
        return URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    private func makeUpdatePackage(payload: Data) -> AppUpdatePackage {
        let digest = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        return AppUpdatePackage(
            name: "CleanNest-0.15.4-79.pkg",
            downloadURL: URL(string: "https://dl.cleannest.si/releases/download/v0.15.4/CleanNest-0.15.4-79.pkg")!,
            byteCount: Int64(payload.count),
            sha256: digest,
            version: "0.15.4",
            build: "79"
        )
    }

    private func buildZipArchive(entries: [String: Data]) async throws -> Data {
        let staging = tempRoot.appendingPathComponent("zip-src-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        for (relativePath, content) in entries {
            let fileURL = staging.appendingPathComponent(relativePath)
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: fileURL)
        }
        let zipURL = tempRoot.appendingPathComponent("fixture-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: zipURL) }
        _ = try await CommandRunner().runChecked(
            executable: URL(fileURLWithPath: "/bin/bash"),
            arguments: ["-c", #"cd "$1" && /usr/bin/zip -q -r "$2" ."#, "ZipFixture", staging.path, zipURL.path],
            timeout: 15
        )
        return try Data(contentsOf: zipURL)
    }

    private func buildZipArchiveWithTraversalEntry(
        infoData: Data,
        codeResourcesData: Data,
        rulesData: Data
    ) async throws -> Data {
        let zipURL = tempRoot.appendingPathComponent("traversal-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: zipURL) }
        let script = """
        import sys, zipfile
        with zipfile.ZipFile(sys.argv[1], "w", compression=zipfile.ZIP_DEFLATED) as zf:
            zf.writestr("CleanNestAgentRules.bundle/Contents/Info.plist", sys.argv[2])
            zf.writestr("CleanNestAgentRules.bundle/Contents/_CodeSignature/CodeResources", sys.argv[3])
            zf.writestr("CleanNestAgentRules.bundle/Contents/Resources/AgentRules.json", sys.argv[4])
            zf.writestr("../../evil.txt", "escaped")
            zf.writestr("CleanNestAgentRules.bundle/Contents/Resources/../../evil.txt", "escaped2")
        """
        _ = try await CommandRunner().runChecked(
            executable: URL(fileURLWithPath: "/usr/bin/python3"),
            arguments: [
                "-I", "-c", script,
                zipURL.path,
                String(decoding: infoData, as: UTF8.self),
                String(decoding: codeResourcesData, as: UTF8.self),
                String(decoding: rulesData, as: UTF8.self)
            ],
            timeout: 15
        )
        return try Data(contentsOf: zipURL)
    }
}

private enum StubOverflowError: Error, Equatable {
    case tooLarge
}

private final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) {
        self.value = value
    }

    func withLock<Result>(_ body: (inout Value) throws -> Result) rethrows -> Result {
        lock.lock()
        defer { lock.unlock() }
        return try body(&value)
    }
}

private final class StubUpdateURLProtocol: URLProtocol {
    enum Payload {
        case response(HTTPURLResponse, chunks: [Data])
    }

    typealias Handler = @Sendable (URLRequest) throws -> (Payload, Error?)

    private static let lock = NSLock()
    private static var handler: Handler?

    static func setHandler(_ newHandler: @escaping Handler) {
        lock.lock()
        handler = newHandler
        lock.unlock()
    }

    static func reset() {
        lock.lock()
        handler = nil
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let currentHandler: Handler?
        Self.lock.lock()
        currentHandler = Self.handler
        Self.lock.unlock()

        guard let currentHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        do {
            let (payload, error) = try currentHandler(request)
            switch payload {
            case .response(let response, let chunks):
                if (300...399).contains(response.statusCode),
                   let location = response.value(forHTTPHeaderField: "Location"),
                   let redirectURL = URL(string: location, relativeTo: request.url)?.absoluteURL {
                    var redirected = URLRequest(url: redirectURL)
                    redirected.httpMethod = request.httpMethod
                    client?.urlProtocol(self, wasRedirectedTo: redirected, redirectResponse: response)
                    // If the session delegate rejects the redirect, URLSession finishes with the 3xx response
                    // once we deliver the response and finish loading.
                    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                    client?.urlProtocolDidFinishLoading(self)
                    return
                }
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                for chunk in chunks {
                    client?.urlProtocol(self, didLoad: chunk)
                }
                if let error {
                    client?.urlProtocol(self, didFailWithError: error)
                } else {
                    client?.urlProtocolDidFinishLoading(self)
                }
            }
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

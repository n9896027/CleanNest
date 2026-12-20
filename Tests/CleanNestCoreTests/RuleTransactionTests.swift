import Foundation
import XCTest
@testable import CleanNest
@testable import CleanNestCore

final class RuleTransactionTests: XCTestCase {
    private var root: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
    }

    override func tearDownWithError() throws { try fm.removeItem(at: root) }

    private func store() -> AgentRuleCatalogStore {
        AgentRuleCatalogStore(directory: root, signatureCheck: { _ in })
    }

    private func source(_ revision: String, _ seconds: Double) throws -> URL {
        let url = root.appendingPathComponent(revision + ".bundle", isDirectory: true)
        let dir = url.appendingPathComponent("Contents/Resources")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let catalog = try AgentRuleCatalog(revision: revision,
            issuedAt: AgentRuleCatalog.builtIn.issuedAt.addingTimeInterval(seconds),
            providers: AgentRuleCatalog.builtIn.providers)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(catalog).write(to: dir.appendingPathComponent("AgentRules.json"))
        return url
    }

    @discardableResult
    private func install(_ url: URL, into store: AgentRuleCatalogStore) throws -> AgentRuleCatalog {
        try store.install(from: url, expected: store.inspect(source: url), operation: store.beginOperation())
    }

    func testInspectApprovalAndFinalReadbackRollback() throws {
        let old = try install(source("old", 10), into: store())
        let incoming = try source("next", 20)
        let alternate = try source("alternate", 20)
        let replacement = try source("replacement", 30)
        let expected = try store().inspect(source: incoming)
        XCTAssertThrowsError(try store().install(from: replacement, expected: expected, operation: store().beginOperation()))
        let relative = "Contents/Resources/AgentRules.json"
        for swap in [nil, alternate, replacement] as [URL?] {
            let target = store().installedBundleURL
            let before = try Data(contentsOf: target.appendingPathComponent(relative))
            let fault = AgentRuleCatalogStore(directory: root) { url in
                guard url == target,
                      try Data(contentsOf: url.appendingPathComponent(relative)) != before else { return }
                guard let swap else { throw POSIXError(.EIO) }
                try Data(contentsOf: swap.appendingPathComponent(relative))
                    .write(to: url.appendingPathComponent(relative), options: .atomic)
            }
            XCTAssertThrowsError(try install(incoming, into: fault))
            XCTAssertEqual(try Data(contentsOf: target.appendingPathComponent(relative)), before)
            XCTAssertEqual(store().load().0, old)
        }
        XCTAssertEqual(try install(incoming, into: store()), expected)
        XCTAssertEqual(store().load().0, expected)
    }

    func testMissingRejectedAndTransientInstalledReadAreDistinct() throws {
        let target = store().installedBundleURL
        let old = try source("old", 10)
        let next = try source("next", 20)
        let unavailable = AgentRuleCatalogStore(directory: root) { url in
            if url == target { throw POSIXError(.EACCES) }
        }
        XCTAssertEqual(store().load().1, .builtIn)
        XCTAssertThrowsError(try install(old, into: unavailable))
        XCTAssertFalse(fm.fileExists(atPath: target.path))
        XCTAssertEqual(store().load().1, .builtIn)
        let accepted = try install(old, into: store())
        XCTAssertThrowsError(try install(next, into: unavailable)) {
            XCTAssertEqual(($0 as? POSIXError)?.code, .EACCES)
        }
        let rejected = AgentRuleCatalogStore(directory: root) { url in
            if url == target { throw AgentRuleCatalogStoreError.signerMismatch }
        }
        XCTAssertEqual(rejected.load().1, .rejectedBundle(target))
        XCTAssertThrowsError(try install(next, into: rejected)) {
            guard case AgentRuleCatalogStoreError.signerMismatch = $0 else { return XCTFail("\($0)") }
        }
        XCTAssertEqual(store().load().0, accepted)
    }

    func testPersistentFloorRejectsDowngradesAndTimestampCollisionsUntilReset() throws {
        let same = try source("collision", 0)
        let older = try source("older", 5)
        let accepted = try source("accepted", 10)
        let peer = try source("peer", 10)
        let target = store().installedBundleURL
        XCTAssertThrowsError(try install(same, into: store()))
        try fm.copyItem(at: same, to: target)
        XCTAssertEqual(store().load().1, .rejectedBundle(target))
        try store().reset()
        try install(accepted, into: store())
        for url in [older, peer] {
            try fm.removeItem(at: target)
            XCTAssertEqual(store().load().1, .rejectedBundle(target))
            XCTAssertThrowsError(try install(url, into: store()))
            try fm.copyItem(at: url, to: target)
            XCTAssertEqual(store().load().1, .rejectedBundle(target))
        }
        try store().reset()
        XCTAssertEqual(try install(older, into: store()).revision, "older")
        try Data("bad".utf8).write(to: root.appendingPathComponent("AgentRules.floor.json"))
        XCTAssertThrowsError(try install(accepted, into: store()))
        XCTAssertEqual(store().load().1, .rejectedBundle(target))
        try store().reset()
        XCTAssertEqual(store().load().1, .builtIn)
    }

    func testTwoStoresSerializeInstallLoadResetAndRejectLateCallbacks() throws {
        let reader = store()
        let target = reader.installedBundleURL
        let source = try source("next", 20)
        let expected = try reader.inspect(source: source)
        let entered = DispatchSemaphore(value: 0)
        let resume = DispatchSemaphore(value: 0)
        let writer = AgentRuleCatalogStore(directory: root) { url in
            if url == target {
                entered.signal()
                XCTAssertEqual(resume.wait(timeout: .now() + 10), .success)
            }
        }
        let operation = reader.beginOperation()
        let done = DispatchGroup()
        DispatchQueue.global().async(group: done) {
            do {
                let result = try writer.install(from: source, expected: expected, operation: operation)
                XCTAssertEqual(result, expected)
            } catch { XCTFail("\(error)") }
        }
        XCTAssertEqual(entered.wait(timeout: .now() + 10), .success)
        let started = DispatchSemaphore(value: 0)
        DispatchQueue.global().async(group: done) {
            started.signal()
            let state = reader.load()
            XCTAssertTrue((state.0 == expected && state.1 == .signedBundle(target)) ||
                          (state.0 == .builtIn && state.1 == .builtIn))
        }
        DispatchQueue.global().async(group: done) {
            started.signal()
            do { try reader.reset() } catch { XCTFail("\(error)") }
        }
        for _ in 0..<2 { XCTAssertEqual(started.wait(timeout: .now() + 10), .success) }
        resume.signal()
        XCTAssertEqual(done.wait(timeout: .now() + 10), .success)
        XCTAssertFalse(writer.isCurrent(operation, committed: true))
        XCTAssertThrowsError(try writer.install(from: source, expected: expected, operation: operation))
        XCTAssertEqual(store().load().1, .builtIn)
    }

    func testProjectionExactByteLimitsNonzeroExitAndTimeout() async throws {
        for size in [524287, 524288, 524289, 1048575, 1048576, 1048577, -1, -2] {
            let dir = root.appendingPathComponent(String(size))
            try fm.createDirectory(at: dir, withIntermediateDirectories: false)
            let tool = dir.appendingPathComponent("project")
            let body = size == -2 ? "exec /bin/sleep 30" :
                (size == -1 ? "printf partial; exit 4" : "exec /usr/bin/head -c \(size) /dev/zero")
            try Data("""
                #!/bin/sh
                test "$PATH" = /usr/bin:/bin && test "$LC_ALL" = C && test -z "$HOME" || exit 5
                \(body)
                """.utf8).write(to: tool)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
            let valid = (1...1048576).contains(size)
            var verified = 0
            var installed = 0
            do {
                let bundle = try await AgentRuleCatalogArchiveStager.stageBundle(
                    from: Data([1]), in: dir, executable: tool, timeout: size == -2 ? 0.2 : 10)
                verified += 1
                XCTAssertTrue(valid)
                for file in AgentRuleCatalogArchiveStager.expectedRelativeFiles {
                    XCTAssertEqual(try Data(contentsOf: bundle.appendingPathComponent(file)).count, size)
                }
                installed += 1
            } catch {
                XCTAssertFalse(valid, "size \(size): \(error)")
                XCTAssertEqual(error as? AgentRuleCatalogArchiveStagingError, .invalidArchive)
                XCTAssertFalse(fm.fileExists(atPath: dir.appendingPathComponent(AgentRuleCatalogArchiveStager.bundleName).path))
            }
            XCTAssertEqual(verified, valid ? 1 : 0)
            XCTAssertEqual(installed, valid ? 1 : 0)
        }
    }
}

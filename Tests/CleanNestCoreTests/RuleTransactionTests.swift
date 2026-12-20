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

    private func source(_ revision: String, _ seconds: Double, filename: String? = nil) throws -> URL {
        let url = root.appendingPathComponent((filename ?? revision) + ".bundle", isDirectory: true)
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

    private var target: URL { store().installedBundleURL }
    private var backup: URL { root.appendingPathComponent(".AgentRules.previous.bundle", isDirectory: true) }
    private var floor: URL { root.appendingPathComponent("AgentRules.floor.json") }
    private var previous: URL { root.appendingPathComponent(".AgentRules.previous.json") }
    private var state: URL { root.appendingPathComponent("AgentRules.state.json") }
    private let relative = "Contents/Resources/AgentRules.json"

    @MainActor
    private func assertStartup(_ reader: AgentRuleCatalogStore, _ catalog: AgentRuleCatalog,
                               _ source: AgentRuleCatalogSource) {
        let result = reader.load()
        XCTAssertEqual(result.0, catalog)
        XCTAssertEqual(result.1, source)
        let presentation = AgentWorkspacePresentationState()
        presentation.applyLoadedRules(result)
        XCTAssertEqual(presentation.ruleCatalog, catalog)
        XCTAssertEqual(presentation.ruleCatalogSource, source)
        XCTAssertEqual(presentation.ruleCatalogDiagnostic, result.2)
        XCTAssertFalse(result.2.isEmpty)
        XCTAssertNotEqual(presentation.ruleCatalog.revision, "丙")
    }

    private struct Snapshot {
        let catalog: AgentRuleCatalog
        let floor: Data
        let state: Data
        let bundle: Data
    }

    private func committed() throws -> Snapshot {
        let old = try install(source("甲", 10), into: store())
        return try Snapshot(catalog: old, floor: Data(contentsOf: floor), state: Data(contentsOf: state),
                            bundle: Data(contentsOf: target.appendingPathComponent(relative)))
    }

    private func interrupt(_ old: Snapshot?, at failure: AgentRuleCatalogStore.Mutation? = nil) throws -> Data {
        let approved = try source("乙", 20)
        let later = try source("丙", 30)
        let bytes = try Data(contentsOf: later.appendingPathComponent(relative))
        let installed = target
        let destination = installed.appendingPathComponent(relative)
        let approvedBytes = try Data(contentsOf: approved.appendingPathComponent(relative))
        var writer = AgentRuleCatalogStore(directory: root) { url in
            if failure == nil, url == installed, try Data(contentsOf: destination) == approvedBytes {
                try bytes.write(to: destination, options: .atomic)
            }
        }
        writer.beforeMutation = { step in
            if step == failure { throw POSIXError(.ENOSPC) }
            if step == .quarantine { throw POSIXError(.EACCES) }
        }
        let operation = writer.beginOperation()
        let incoming = failure == nil ? approved : later
        XCTAssertThrowsError(try writer.install(from: incoming, expected: writer.inspect(source: incoming),
                                                operation: operation)) { error in
            guard case AgentRuleCatalogStoreError.recoveryFailed(let original, let recovery) = error else {
                return XCTFail("Missing combined rejection: \(error)")
            }
            if failure == nil {
                guard case AgentRuleCatalogStoreError.staleCatalog = original else { return XCTFail("\(original)") }
            } else {
                XCTAssertEqual((original as? POSIXError)?.code, .ENOSPC)
            }
            XCTAssertEqual((recovery as? POSIXError)?.code, .EACCES)
            XCTAssertTrue(error.localizedDescription.contains(original.localizedDescription))
            XCTAssertTrue(error.localizedDescription.contains(recovery.localizedDescription))
        }
        XCTAssertTrue(writer.isCurrent(operation))
        XCTAssertFalse(writer.isCurrent(operation, committed: true))
        XCTAssertEqual(try Data(contentsOf: destination), bytes)
        let pending = try Data(contentsOf: state)
        XCTAssertLessThanOrEqual(pending.count, 4096)
        XCTAssertTrue(String(decoding: pending, as: UTF8.self).contains(old == nil ? "installing" : "replacing"))
        XCTAssertEqual(try fm.attributesOfItem(atPath: state.path)[.posixPermissions] as? Int, 0o600)
        if let old {
            XCTAssertEqual(try Data(contentsOf: floor), old.floor)
            XCTAssertEqual(try Data(contentsOf: previous), old.floor)
            XCTAssertEqual(try Data(contentsOf: backup.appendingPathComponent(relative)), old.bundle)
        } else {
            for url in [floor, previous, backup] { XCTAssertFalse(fm.fileExists(atPath: url.path)) }
        }
        return pending
    }

    @MainActor
    private func assertRestored(_ old: Snapshot) throws {
        for _ in 0..<2 {
            assertStartup(store(), old.catalog, .signedBundle(target))
            XCTAssertEqual(try Data(contentsOf: target.appendingPathComponent(relative)), old.bundle)
            XCTAssertEqual(try Data(contentsOf: floor), old.floor)
            XCTAssertEqual(try Data(contentsOf: state), old.state)
            for url in [previous, backup] { XCTAssertFalse(fm.fileExists(atPath: url.path)) }
        }
    }

    @MainActor
    func testRestartRestoresCommittedBundleAfterRejectedSwapAndFailedQuarantine() async throws {
        let old = try committed()
        _ = try interrupt(old)
        try assertRestored(old)
    }

    @MainActor
    func testInterruptedFirstInstallCannotMigrateEvenAcrossFailedRestartCleanup() async throws {
        let pending = try interrupt(nil)
        var reader = store()
        reader.beforeMutation = { if $0 == .quarantine { throw POSIXError(.EACCES) } }
        assertStartup(reader, .builtIn, .rejectedBundle(target))
        XCTAssertEqual(try Data(contentsOf: state), pending)
        XCTAssertFalse(fm.fileExists(atPath: floor.path))
        XCTAssertEqual(try store().inspect(source: target).revision, "丙")
        for _ in 0..<2 {
            assertStartup(store(), .builtIn, .builtIn)
            for url in [target, backup, previous, floor, state] { XCTAssertFalse(fm.fileExists(atPath: url.path)) }
        }
    }

    @MainActor
    func testRestartAfterFloorWriteOrCommitFailureAndFailedQuarantine() async throws {
        for failure in [AgentRuleCatalogStore.Mutation.writeFloor, .commit] {
            let old = try committed()
            _ = try interrupt(old, at: failure)
            try assertRestored(old)
            try store().reset()
        }
    }

    @MainActor
    func testRestartBetweenFloorAndStateWritesRevertsOnlyProposedFloor() async throws {
        let old = try committed()
        let pending = try interrupt(old, at: .commit)
        let other = root.appendingPathComponent("separate", isDirectory: true)
        let writer = AgentRuleCatalogStore(directory: other, signatureCheck: { _ in })
        try install(target, into: writer)
        let proposed = try Data(contentsOf: other.appendingPathComponent(floor.lastPathComponent))
        try install(source("丁", 40), into: writer)
        let unrelated = try Data(contentsOf: other.appendingPathComponent(floor.lastPathComponent))
        try unrelated.write(to: floor, options: .atomic)
        assertStartup(store(), .builtIn, .rejectedBundle(target))
        XCTAssertEqual(try Data(contentsOf: floor), unrelated)
        XCTAssertEqual(try Data(contentsOf: state), pending)
        XCTAssertEqual(try Data(contentsOf: previous), old.floor)
        try proposed.write(to: floor, options: .atomic)
        try assertRestored(old)
    }

    @MainActor
    func testRestartWithDamagedBackupPreservesEvidenceAndFallsBack() async throws {
        let old = try committed()
        let pending = try interrupt(old)
        let damaged = backup.appendingPathComponent(relative)
        let later = try Data(contentsOf: target.appendingPathComponent(relative))
        try later.write(to: damaged)
        for _ in 0..<2 {
            assertStartup(store(), .builtIn, .rejectedBundle(target))
            XCTAssertEqual(try Data(contentsOf: damaged), later)
            XCTAssertEqual(try Data(contentsOf: target.appendingPathComponent(relative)), later)
            XCTAssertEqual(try Data(contentsOf: state), pending)
            XCTAssertEqual(try Data(contentsOf: floor), old.floor)
            XCTAssertEqual(try Data(contentsOf: previous), old.floor)
        }
        try store().reset()
        for url in [target, backup, previous, floor, state] { XCTAssertFalse(fm.fileExists(atPath: url.path)) }
        assertStartup(store(), .builtIn, .builtIn)
    }

    @MainActor
    func testLegacyMigrationPinsIdentityAndFailedResetRestoresState() async throws {
        let legacy = try source("甲", 10)
        try fm.copyItem(at: legacy, to: target)
        let catalog = try store().inspect(source: legacy)
        assertStartup(store(), catalog, .signedBundle(target))
        let old = try Snapshot(catalog: catalog, floor: Data(contentsOf: floor), state: Data(contentsOf: state),
                               bundle: Data(contentsOf: target.appendingPathComponent(relative)))
        var fault = store()
        fault.beforeMutation = { if $0 == .resetState { throw POSIXError(.EACCES) } }
        XCTAssertThrowsError(try fault.reset())
        try assertRestored(old)
        try fm.removeItem(at: target)
        try fm.copyItem(at: source("丙", 30), to: target)
        assertStartup(store(), .builtIn, .rejectedBundle(target))
        XCTAssertEqual(try Data(contentsOf: floor), old.floor)
        XCTAssertEqual(try Data(contentsOf: state), old.state)
        XCTAssertThrowsError(try install(source("丁", 40), into: store()))
    }

    @MainActor
    func testEncodedFloorExactByteLimitAndOversizeBeforeReplacement() async throws {
        let base = try committed()
        let padding = 4096 - base.floor.count
        let exact = try source("乙" + String(repeating: " ", count: padding), 20, filename: "第1项-4.096")
        let large = try source("丙" + String(repeating: " ", count: padding + 1), 30, filename: "第2项-4.097")
        let accepted = try install(exact, into: store())
        let old = try Snapshot(catalog: accepted, floor: Data(contentsOf: floor), state: Data(contentsOf: state),
                               bundle: Data(contentsOf: target.appendingPathComponent(relative)))
        XCTAssertEqual(old.floor.count, 4096)
        for url in [state, floor] {
            XCTAssertEqual(try fm.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int, 0o600)
        }
        try assertRestored(old)
        let inode = try fm.attributesOfItem(atPath: target.path)[.systemFileNumber] as? UInt64
        XCTAssertNotNil(inode)
        XCTAssertThrowsError(try install(large, into: store())) {
            XCTAssertEqual($0 as? AgentRuleCatalogError, .oversizedCatalog)
        }
        XCTAssertEqual(try fm.attributesOfItem(atPath: target.path)[.systemFileNumber] as? UInt64, inode)
        try assertRestored(old)
        XCTAssertEqual(try install(source("丁", 40), into: store()).revision, "丁")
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

import Darwin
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
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: floor.path)
        assertStartup(store(), .builtIn, .rejectedBundle(target))
        XCTAssertEqual(try Data(contentsOf: floor), unrelated)
        XCTAssertEqual(try Data(contentsOf: state), pending)
        XCTAssertEqual(try Data(contentsOf: previous), old.floor)
        try proposed.write(to: floor, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: floor.path)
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
        let catalog = try makeLegacyPair(0o644).catalog
        XCTAssertFalse(fm.fileExists(atPath: state.path))
        XCTAssertFalse(fm.fileExists(atPath: target.path))
        XCTAssertTrue(fm.fileExists(atPath: legacyTarget.path))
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

    private var legacyTarget: URL { root.appendingPathComponent("AgentRules.bundle", isDirectory: true) }
    private var lockFile: URL { root.appendingPathComponent("AgentRules.lock") }

    private func mode(_ url: URL) throws -> Int {
        try XCTUnwrap(fm.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }

    private func inode(_ url: URL) throws -> UInt64 {
        try XCTUnwrap(fm.attributesOfItem(atPath: url.path)[.systemFileNumber] as? UInt64)
    }

    private func makeLegacyPair(_ permissions: Int) throws -> Snapshot {
        let old = try committed()
        try fm.moveItem(at: target, to: legacyTarget)
        try fm.removeItem(at: state)
        try fm.setAttributes([.posixPermissions: permissions], ofItemAtPath: floor.path)
        return old
    }

    @MainActor
    func testUnmarkedCurrentAndUnprovenLegacyNeverBecomeCommitted() async throws {
        let later = try source("丙", 30)
        XCTAssertNotEqual(target, legacyTarget)
        try fm.copyItem(at: later, to: target)
        for _ in 0..<2 {
            assertStartup(store(), .builtIn, .rejectedBundle(target))
            XCTAssertEqual(try store().inspect(source: target).revision, "丙")
            for url in [state, floor] { XCTAssertFalse(fm.fileExists(atPath: url.path)) }
        }
        try Data("broken".utf8).write(to: state)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: state.path)
        assertStartup(store(), .builtIn, .rejectedBundle(target))
        XCTAssertEqual(try Data(contentsOf: state), Data("broken".utf8))
        try store().reset()
        try fm.copyItem(at: later, to: legacyTarget)
        for _ in 0..<2 {
            assertStartup(store(), .builtIn, .rejectedBundle(legacyTarget))
            XCTAssertEqual(try store().inspect(source: legacyTarget).revision, "丙")
            for url in [state, floor, target] { XCTAssertFalse(fm.fileExists(atPath: url.path)) }
        }
        let approved = try install(source("乙", 20), into: store())
        XCTAssertFalse(fm.fileExists(atPath: legacyTarget.path))
        assertStartup(store(), approved, .signedBundle(target))
    }

    @MainActor
    func testLegacyFloorRequiresExactIdentityBeforePrivatization() async throws {
        for permissions in [0o644, 0o400, 0o444, 0o600] {
            let old = try makeLegacyPair(permissions)
            let original = try inode(floor)
            try assertRestored(old)
            XCTAssertNotEqual(try inode(floor), original)
            XCTAssertFalse(fm.fileExists(atPath: legacyTarget.path))
            for url in [floor, state] { XCTAssertEqual(try mode(url), 0o600) }
            try store().reset()
        }
        let old = try makeLegacyPair(0o644)
        let original = try inode(floor)
        let invalid = AgentRuleCatalogStore(directory: root) { _ in throw AgentRuleCatalogStoreError.signerMismatch }
        XCTAssertEqual(invalid.load().0, .builtIn)
        try fm.removeItem(at: legacyTarget)
        try fm.copyItem(at: source("丙", 30), to: legacyTarget)
        assertStartup(store(), .builtIn, .rejectedBundle(legacyTarget))
        XCTAssertThrowsError(try install(source("早", 5), into: store()))
        XCTAssertEqual(try inode(floor), original)
        XCTAssertEqual(try mode(floor), 0o644)
        XCTAssertEqual(try Data(contentsOf: floor), old.floor)
        XCTAssertFalse(fm.fileExists(atPath: state.path))
        let accepted = try install(source("乙", 20), into: store())
        XCTAssertFalse(fm.fileExists(atPath: legacyTarget.path))
        assertStartup(store(), accepted, .signedBundle(target))
    }

    @MainActor
    func testUnmarkedCurrentBlocksLegacyAndInterruptedConfirmationKeepsFloor() async throws {
        let old = try makeLegacyPair(0o600)
        try fm.copyItem(at: source("丙", 30), to: target)
        assertStartup(store(), .builtIn, .rejectedBundle(target))
        XCTAssertFalse(fm.fileExists(atPath: state.path))
        XCTAssertEqual(try Data(contentsOf: floor), old.floor)
        XCTAssertEqual(try store().inspect(source: legacyTarget), old.catalog)
        try fm.removeItem(at: legacyTarget)
        try fm.moveItem(at: target, to: legacyTarget)
        var fault = store()
        fault.beforeMutation = {
            if $0 == .commit { throw POSIXError(.ENOSPC) }
            if $0 == .quarantine { throw POSIXError(.EACCES) }
        }
        let approved = try source("乙", 20)
        XCTAssertThrowsError(try install(approved, into: fault))
        XCTAssertEqual(try Data(contentsOf: previous), old.floor)
        XCTAssertEqual(try Data(contentsOf: floor), old.floor)
        XCTAssertTrue(fm.fileExists(atPath: state.path))
        XCTAssertThrowsError(try install(source("早", 5), into: store()))
        XCTAssertEqual(try Data(contentsOf: floor), old.floor)
        assertStartup(store(), .builtIn, .rejectedBundle(legacyTarget))
        XCTAssertEqual(try install(approved, into: store()).revision, "乙")
    }

    @MainActor
    func testPendingLegacyPathRecoveryAndChangedMarkerRefusal() async throws {
        // Simulate a pre-split writer, which never encoded a target.
        let pending = try parentMarker(try interrupt(nil))
        try fm.moveItem(at: target, to: legacyTarget)
        var fault = store()
        fault.beforeMutation = { if $0 == .quarantine { throw POSIXError(.EACCES) } }
        assertStartup(fault, .builtIn, .rejectedBundle(target))
        XCTAssertEqual(try Data(contentsOf: state), pending)
        XCTAssertEqual(try store().inspect(source: legacyTarget).revision, "丙")
        assertStartup(store(), .builtIn, .rejectedBundle(legacyTarget))
        let saved = try XCTUnwrap(try quarantined().first)
        XCTAssertEqual(try store().inspect(source: saved).revision, "丙")
        for url in [legacyTarget, state, floor] { XCTAssertFalse(fm.fileExists(atPath: url.path)) }
        let marker = state
        let changed = Data(#"{"installing":{"next":"AA=="}}"#.utf8)
        fault.beforeMutation = { if $0 == .moveBundle { try changed.write(to: marker) } }
        XCTAssertThrowsError(try install(source("乙", 20), into: fault))
        XCTAssertEqual(try Data(contentsOf: state), changed)
        for url in [target, floor] { XCTAssertFalse(fm.fileExists(atPath: url.path)) }
    }

    func testUnsafeLegacyFloorNeverRewrittenOrAccepted() throws {
        let old = try makeLegacyPair(0o600)
        let original = try inode(floor)
        for permissions in [0o664, 0o620, 0o666, 0o602, 0o700, 0o1600] {
            try fm.setAttributes([.posixPermissions: permissions], ofItemAtPath: floor.path)
            let result = store().load()
            XCTAssertEqual(result.0, .builtIn)
            XCTAssertTrue(result.1.isExternal)
            XCTAssertThrowsError(try install(source("乙", 20), into: store()))
            XCTAssertEqual(try Data(contentsOf: floor), old.floor)
            XCTAssertEqual(try mode(floor), permissions)
            XCTAssertEqual(try inode(floor), original)
            XCTAssertFalse(fm.fileExists(atPath: state.path))
            XCTAssertFalse(fm.fileExists(atPath: target.path))
        }
    }

    @MainActor
    func testStrictRecordModesProtectCommitAndRollback() async throws {
        let old = try committed()
        func check(_ url: URL, _ marker: Data) throws {
            for permissions in [0o644, 0o666, 0o400, 0o700, 0o1600] {
                try fm.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
                assertStartup(store(), .builtIn, .rejectedBundle(target))
                XCTAssertThrowsError(try install(source("丁", 40), into: store()))
                XCTAssertEqual(try mode(url), permissions)
                XCTAssertEqual(try Data(contentsOf: state), marker)
                XCTAssertEqual(try Data(contentsOf: floor), old.floor)
            }
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
        for url in [state, floor] { try check(url, old.state) }
        let pending = try interrupt(old)
        try check(previous, pending)
        try assertRestored(old)
    }

    private func withInvalidFiles(at url: URL, check: () throws -> Void) throws {
        let saved = root.appendingPathComponent("original")
        try fm.moveItem(at: url, to: saved)
        try fm.createSymbolicLink(at: url, withDestinationURL: saved)
        try check()
        try fm.removeItem(at: url)
        try fm.linkItem(at: saved, to: url)
        try check()
        try fm.removeItem(at: url)
        XCTAssertEqual(mkfifo(url.path, 0o600), 0)
        try check()
        try fm.removeItem(at: url)
        try fm.createDirectory(at: url, withIntermediateDirectories: false)
        try check()
        try fm.removeItem(at: url)
        try fm.moveItem(at: saved, to: url)
    }

    @MainActor
    func testRecordSymlinksHardLinksAndNonRegularFilesFailClosed() async throws {
        let old = try committed()
        for url in [state, floor] {
            try withInvalidFiles(at: url) {
                assertStartup(store(), .builtIn, .rejectedBundle(target))
                XCTAssertThrowsError(try install(source("乙", 20), into: store()))
            }
        }
        let pending = try interrupt(old)
        try withInvalidFiles(at: previous) {
            assertStartup(store(), .builtIn, .rejectedBundle(target))
            XCTAssertEqual(try Data(contentsOf: state), pending)
        }
        try assertRestored(old)
    }

    @MainActor
    func testInvalidLockAndInodeReplacementPreservePendingEvidence() async throws {
        let old = try committed()
        let pending = try interrupt(old)
        let incoming = try source("丁", 40)
        let bytes = try Data(contentsOf: target.appendingPathComponent(relative))
        let original = try inode(lockFile)
        func check(_ reader: AgentRuleCatalogStore) throws {
            assertStartup(reader, .builtIn, .rejectedBundle(target))
            XCTAssertThrowsError(try reader.reset())
            XCTAssertThrowsError(try install(incoming, into: reader))
            XCTAssertEqual(try Data(contentsOf: state), pending)
            XCTAssertEqual(try Data(contentsOf: floor), old.floor)
            XCTAssertEqual(try Data(contentsOf: previous), old.floor)
            XCTAssertEqual(try Data(contentsOf: backup.appendingPathComponent(relative)), old.bundle)
            XCTAssertEqual(try Data(contentsOf: target.appendingPathComponent(relative)), bytes)
        }
        try withInvalidFiles(at: lockFile) { try check(store()) }
        for permissions in [0o644, 0o666, 0o400, 0o700, 0o1600] {
            try fm.setAttributes([.posixPermissions: permissions], ofItemAtPath: lockFile.path)
            try check(store())
            XCTAssertEqual(try mode(lockFile), permissions)
        }
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: lockFile.path)
        XCTAssertEqual(try inode(lockFile), original)
        var raced = store()
        let path = lockFile
        raced.beforeMutation = { step in
            guard step == .acquireLock else { return }
            let saved = path.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
            try FileManager.default.moveItem(at: path, to: saved)
            try Data().write(to: path)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path.path)
        }
        try check(raced)
        XCTAssertNotEqual(try inode(lockFile), original)
        try assertRestored(old)
    }

    @MainActor
    func testResetRollsBackBothPathsAndRetainsLockInode() async throws {
        let old = try committed()
        let original = try inode(lockFile)
        XCTAssertEqual(try mode(lockFile), 0o600)
        try fm.moveItem(at: target, to: legacyTarget)
        try assertRestored(old)
        try fm.copyItem(at: source("丙", 30), to: legacyTarget)
        let paths = [target, legacyTarget, floor, state]
        let before = try paths.map(inode)
        var fault = store()
        fault.beforeMutation = { if $0 == .resetState { throw POSIXError(.EIO) } }
        XCTAssertThrowsError(try fault.reset())
        XCTAssertEqual(try paths.map(inode), before)
        try assertRestored(old)
        try store().reset()
        for url in paths { XCTAssertFalse(fm.fileExists(atPath: url.path)) }
        XCTAssertEqual(try inode(lockFile), original)
        XCTAssertEqual(store().load().1, .builtIn)
        _ = try committed()
        XCTAssertEqual(try inode(lockFile), original)
    }

    private var quarantine: URL { root.appendingPathComponent(".AgentRules.quarantine", isDirectory: true) }

    private func quarantined() throws -> [URL] {
        try fm.contentsOfDirectory(at: quarantine, includingPropertiesForKeys: nil)
    }

    // The parent encoded installing and replacing without a target. Rebuild
    // that JSON independently of the store's private Codable representation.
    private func parentMarker(_ data: Data, kind: String = "installing") throws -> Data {
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: [String: String]])
        let fields = try XCTUnwrap(object[kind])
        XCTAssertEqual(fields["target"], "AgentRules.current.bundle")
        let old = try JSONSerialization.data(withJSONObject: [kind: fields.filter { $0.key != "target" }],
                                             options: [.sortedKeys, .withoutEscapingSlashes])
        try old.write(to: state)
        XCTAssertEqual(try mode(state), 0o600)
        return old
    }

    private func checkLegacyReinstall(direct: Bool) throws {
        let other = try source("乙", 20, filename: "approved")
        for exitBeforeMove in [true, false] {
            try fm.copyItem(at: source("甲", 10), to: legacyTarget)
            let sourceURL = direct ? legacyTarget : other
            let approved = try store().inspect(source: sourceURL)
            let original = try inode(legacyTarget)
            let content = try Data(contentsOf: legacyTarget.appendingPathComponent(relative))
            if exitBeforeMove {
                try runProcess(direct ? .legacySource : .alternateSource, exitCode: 75)
                let marker = try Data(contentsOf: state)
                XCTAssertTrue(String(decoding: marker, as: UTF8.self).contains("AgentRules.current.bundle"))
                XCTAssertEqual(try mode(state), 0o600)
                XCTAssertLessThanOrEqual(marker.count, 4096)
            } else {
                // Remove the staged source so FileManager.moveItem itself fails.
                let dir = try XCTUnwrap(root)
                let existing = Set(try fm.contentsOfDirectory(atPath: dir.path))
                var writer = store()
                writer.beforeMutation = { step in
                    guard step == .moveBundle else { return }
                    let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
                    let staging = files.filter { !existing.contains($0) && $0.hasPrefix(".AgentRules-") && $0.hasSuffix(".bundle") }
                    guard staging.count == 1 else { throw POSIXError(.EINVAL) }
                    try FileManager.default.removeItem(at: dir.appendingPathComponent(staging[0]))
                }
                XCTAssertThrowsError(try install(sourceURL, into: writer)) {
                    XCTAssertEqual(($0 as NSError).domain, NSCocoaErrorDomain)
                    XCTAssertEqual(($0 as NSError).code, NSFileNoSuchFileError)
                }
                XCTAssertFalse(fm.fileExists(atPath: state.path))
            }
            for _ in 0..<2 {
                let result = store().load()
                XCTAssertEqual(result.0, .builtIn)
                XCTAssertEqual(result.1, .rejectedBundle(legacyTarget))
                XCTAssertTrue(result.2.contains(AgentRuleCatalogStoreError.unconfirmedLegacy.localizedDescription))
                XCTAssertEqual(try inode(legacyTarget), original)
                XCTAssertEqual(try Data(contentsOf: legacyTarget.appendingPathComponent(relative)), content)
                for url in [state, floor, target, previous, quarantine] { XCTAssertFalse(fm.fileExists(atPath: url.path)) }
            }
            XCTAssertEqual(try install(sourceURL, into: store()), approved)
            XCTAssertEqual(store().load().0, approved)
            XCTAssertFalse(fm.fileExists(atPath: legacyTarget.path))
            try store().reset()
        }
    }

    func testDirectLegacyReinstallPreservesOriginalOnExitAndMoveFailure() throws {
        try checkLegacyReinstall(direct: true)
    }

    func testAlternateReinstallPreservesLegacyOnExitAndMoveFailure() throws {
        try checkLegacyReinstall(direct: false)
    }

    func testParentPendingJSONPreservesBothNamesThroughRetryAndResetRollback() throws {
        _ = try parentMarker(try interrupt(nil))
        try fm.copyItem(at: source("旧", 15), to: legacyTarget)
        let ids = try Set([inode(target), inode(legacyTarget)])
        for _ in 0..<2 {
            let result = store().load()
            XCTAssertEqual(result.0, .builtIn)
            XCTAssertEqual(result.1, .rejectedBundle(legacyTarget))
            XCTAssertTrue(result.2.contains(AgentRuleCatalogStoreError.unconfirmedLegacy.localizedDescription))
            XCTAssertEqual(try Set(quarantined().map(inode)), ids)
            XCTAssertEqual(try Set(quarantined().map { try store().inspect(source: $0).revision }), ["旧", "丙"])
            for url in [state, target, legacyTarget, floor] { XCTAssertFalse(fm.fileExists(atPath: url.path)) }
        }
        let approved = try install(source("乙", 20), into: store())
        XCTAssertEqual(store().load().0, approved)
        XCTAssertEqual(try Set(quarantined().map(inode)), ids)
        try fm.copyItem(at: target, to: legacyTarget)
        try fm.copyItem(at: target, to: backup)
        try fm.copyItem(at: floor, to: previous)
        let all = [target, legacyTarget, backup, previous, floor, quarantine, state, lockFile]
        let originals = try all.map(inode)
        var writer = store()
        writer.beforeMutation = { if $0 == .resetState { throw POSIXError(.EACCES) } }
        XCTAssertThrowsError(try writer.reset())
        XCTAssertEqual(try all.map(inode), originals)
        XCTAssertEqual(try Set(quarantined().map(inode)), ids)
        try store().reset()
        for url in all.dropLast() { XCTAssertFalse(fm.fileExists(atPath: url.path)) }
        XCTAssertEqual(try inode(lockFile), originals.last)
        XCTAssertEqual(store().load().1, .builtIn)
    }

    func testParentReplacingJSONRestoresOnlyVerifiedBackupAndKeepsCandidate() throws {
        let old = try committed()
        _ = try parentMarker(try interrupt(old), kind: "replacing")
        try fm.moveItem(at: target, to: legacyTarget)
        let rejected = try inode(legacyTarget)
        for _ in 0..<2 {
            XCTAssertEqual(store().load().0, old.catalog)
            XCTAssertEqual(try Data(contentsOf: floor), old.floor)
            XCTAssertEqual(try quarantined().map(inode), [rejected])
        }
    }

    func testParentPendingWithPreviousPreservesBothBundlesAndFloor() throws {
        let old = try makeLegacyPair(0o644)
        try fm.removeItem(at: legacyTarget)
        try fm.copyItem(at: source("丙", 30), to: legacyTarget)
        var writer = store()
        writer.beforeMutation = {
            if $0 == .writeFloor { throw POSIXError(.ENOSPC) }
            if $0 == .quarantine { throw POSIXError(.EACCES) }
        }
        let approved = try source("乙", 20)
        XCTAssertThrowsError(try install(approved, into: writer))
        let ids = try Set([inode(target), inode(legacyTarget)])
        _ = try parentMarker(Data(contentsOf: state))
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: floor.path)
        for _ in 0..<2 {
            XCTAssertEqual(store().load().1, .rejectedBundle(legacyTarget))
            XCTAssertEqual(try Set(quarantined().map(inode)), ids)
            XCTAssertEqual(try Data(contentsOf: floor), old.floor)
            XCTAssertEqual(try mode(floor), 0o600)
            for url in [previous, state, legacyTarget, target] { XCTAssertFalse(fm.fileExists(atPath: url.path)) }
        }
        XCTAssertThrowsError(try install(source("早", 5), into: store()))
        XCTAssertEqual(try install(approved, into: store()).revision, "乙")
        XCTAssertEqual(try Set(quarantined().map(inode)), ids)
    }

    func testRejectedInstallDoesNotPrivatizeMatchingLegacyPair() throws {
        let old = try makeLegacyPair(0o444)
        let original = try inode(floor)
        XCTAssertThrowsError(try install(source("早", 5), into: store()))
        XCTAssertEqual(try inode(floor), original)
        XCTAssertEqual(try Data(contentsOf: floor), old.floor)
        XCTAssertEqual(try mode(floor), 0o444)
        XCTAssertFalse(fm.fileExists(atPath: state.path))
        XCTAssertTrue(fm.fileExists(atPath: legacyTarget.path))
    }

    private func exerciseFloorRecovery(_ role: Child, _ code: Int32, mode permissions: Int) throws {
        let old = try makeLegacyPair(permissions)
        try fm.removeItem(at: legacyTarget)
        try fm.copyItem(at: source("丙", 30), to: legacyTarget)
        let original = try inode(floor)
        let legacy = try inode(legacyTarget)
        let approved = try source("乙", 20, filename: "approved")
        let lower = try source("早", 5)
        XCTAssertThrowsError(try install(lower, into: store()))
        XCTAssertEqual(try mode(floor), permissions)
        XCTAssertEqual(try inode(floor), original)
        try runProcess(role, exitCode: code)
        let marker = try Data(contentsOf: state)
        let phase = role == .legacyBeforeFloor ? "installing" :
            (role == .beforeCleanup || role == .afterCleanup ? "finishing" : "preparing")
        XCTAssertTrue(String(decoding: marker, as: UTF8.self).contains(phase))
        XCTAssertLessThanOrEqual(marker.count, 4096)
        XCTAssertEqual(try mode(state), 0o600)
        XCTAssertEqual(try mode(floor), 0o600)
        XCTAssertEqual(try Data(contentsOf: floor), old.floor)
        XCTAssertTrue(String(decoding: marker, as: UTF8.self).contains("AgentRules.current.bundle"))
        if phase != "finishing" { XCTAssertEqual(try inode(floor), original) }
        if role == .beforeCopy || role == .afterCleanup {
            XCTAssertFalse(fm.fileExists(atPath: previous.path))
        } else {
            XCTAssertEqual(try Data(contentsOf: previous), old.floor)
            XCTAssertEqual(try mode(previous), 0o600)
        }
        if role == .afterCopy || role == .beforeCleanup {
            for record in [state, floor, previous] {
                try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: record.path)
                XCTAssertEqual(store().load().1, .rejectedBundle(target))
                XCTAssertThrowsError(try install(approved, into: store()))
                XCTAssertEqual(try Data(contentsOf: state), marker)
                XCTAssertEqual(try Data(contentsOf: previous), old.floor)
                XCTAssertEqual(try Data(contentsOf: floor), old.floor)
                try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: record.path)
            }
        }
        if role == .beforeCleanup {
            var fault = store()
            fault.beforeMutation = { if $0 == .removePrevious { throw POSIXError(.EACCES) } }
            XCTAssertEqual(fault.load().1, .rejectedBundle(target))
            XCTAssertEqual(try Data(contentsOf: state), marker)
            XCTAssertEqual(try Data(contentsOf: previous), old.floor)
        }
        for _ in 0..<2 {
            XCTAssertEqual(store().load().1, .rejectedBundle(legacyTarget))
            XCTAssertEqual(try inode(legacyTarget), legacy)
            XCTAssertEqual(try Data(contentsOf: floor), old.floor)
            XCTAssertEqual(try mode(floor), 0o600)
            for url in [state, previous, target] { XCTAssertFalse(fm.fileExists(atPath: url.path)) }
        }
        XCTAssertThrowsError(try install(lower, into: store())) {
            guard case AgentRuleCatalogStoreError.staleCatalog = $0 else { return XCTFail("\($0)") }
        }
        XCTAssertEqual(try Data(contentsOf: floor), old.floor)
        XCTAssertEqual(try install(approved, into: store()).revision, "乙")
        XCTAssertEqual(store().load().0.revision, "乙")
        try store().reset()
    }

    func testLegacyPreparationSurvivesExitBeforeAndAfterCopy() throws {
        try exerciseFloorRecovery(.beforeCopy, 76, mode: 0o644)
        try exerciseFloorRecovery(.afterCopy, 77, mode: 0o400)
    }

    func testLegacyFloorPrivatizedBeforeReplacementAndRetry() throws {
        for permissions in [0o644, 0o400, 0o444] {
            try exerciseFloorRecovery(.legacyBeforeFloor, 78, mode: permissions)
        }
    }

    func testRestoredFloorSurvivesCopyRemovalFailureAndExitOnEitherSide() throws {
        try exerciseFloorRecovery(.beforeCleanup, 79, mode: 0o600)
        try exerciseFloorRecovery(.afterCleanup, 80, mode: 0o600)
    }

    func testUnknownPreviousWithoutStateStillBlocksExplicitInstall() throws {
        let old = try makeLegacyPair(0o644)
        try fm.copyItem(at: floor, to: previous)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: previous.path)
        XCTAssertEqual(store().load().1, .rejectedBundle(target))
        XCTAssertThrowsError(try install(source("乙", 20), into: store()))
        XCTAssertEqual(try Data(contentsOf: previous), old.floor)
        XCTAssertEqual(try Data(contentsOf: floor), old.floor)
        XCTAssertEqual(try mode(floor), 0o644)
        XCTAssertFalse(fm.fileExists(atPath: state.path))
    }

    private func checkCommitSyncError(_ failure: AgentRuleCatalogStore.Mutation, code: POSIXErrorCode) throws {
        let old = try committed()
        var writer = store()
        let stale = writer.beginOperation()
        let operation = writer.beginOperation()
        let incoming = try source("乙", 20)
        let expected = try writer.inspect(source: incoming)
        writer.beforeMutation = {
            if $0 == failure { throw POSIXError(code) }
            if $0 == .quarantine { XCTFail("unexpected rollback") }
        }
        XCTAssertThrowsError(try writer.install(from: incoming, expected: expected, operation: operation)) {
            guard case AgentRuleCatalogStoreError.commitSyncFailed(let underlying) = $0 else {
                return XCTFail("unexpected error: \($0)")
            }
            XCTAssertEqual((underlying as? POSIXError)?.code, code)
            XCTAssertTrue($0.localizedDescription.contains(underlying.localizedDescription))
        }
        XCTAssertFalse(writer.isCurrent(stale))
        XCTAssertFalse(writer.isCurrent(operation))
        XCTAssertTrue(writer.isCurrent(operation, committed: true))
        XCTAssertThrowsError(try writer.install(from: incoming, expected: expected, operation: stale))
        let visible = try Data(contentsOf: state)
        XCTAssertTrue(String(decoding: visible, as: UTF8.self).contains("committed"))
        XCTAssertNotEqual(visible, old.state)
        XCTAssertNotEqual(try Data(contentsOf: floor), old.floor)
        XCTAssertEqual(try writer.inspect(source: target), expected)
        for url in [floor, state] { XCTAssertEqual(try mode(url), 0o600) }
        XCTAssertEqual(store().load().0, expected)
        XCTAssertEqual(store().load().1, .signedBundle(target))
        XCTAssertEqual(try Data(contentsOf: state), visible)
    }

    func testCommitSyncFailureDoesNotRollBackChangedMarker() throws {
        let old = try committed()
        let marker = state
        let destination = target
        let approved = try source("乙", 20)
        var writer = store()
        writer.beforeMutation = {
            if $0 == .syncCommitDirectory {
                try old.state.write(to: marker)
                throw POSIXError(.EIO)
            }
            if $0 == .quarantine { XCTFail("unexpected rollback of \(destination)") }
        }
        XCTAssertThrowsError(try install(approved, into: writer)) {
            guard case AgentRuleCatalogStoreError.recoveryFailed(let original, let recovery) = $0,
                  case AgentRuleCatalogStoreError.staleCatalog = recovery else { return XCTFail("\($0)") }
            XCTAssertEqual((original as? POSIXError)?.code, .EIO)
        }
        XCTAssertEqual(try Data(contentsOf: state), old.state)
        XCTAssertEqual(try writer.inspect(source: target).revision, "乙")
        XCTAssertEqual(try writer.inspect(source: backup), old.catalog)
        XCTAssertNotEqual(try Data(contentsOf: floor), old.floor)
        XCTAssertEqual(store().load().1, .rejectedBundle(target))
    }

    func testVisibleCommitSurvivesParentOpenFailure() throws {
        try checkCommitSyncError(.openCommitDirectory, code: .EACCES)
    }

    func testVisibleCommitSurvivesParentSyncFailure() throws {
        try checkCommitSyncError(.syncCommitDirectory, code: .EIO)
    }

    // The parent runs the reader. A separately launched XCTest process owns
    // the writer lock, and fresh processes exercise recovery after it exits.
    private enum Child: String {
        case beforeMove, beforeFloor, swapped, blockedRecovery, recover
        case legacySource, alternateSource, beforeCopy, afterCopy, legacyBeforeFloor, beforeCleanup, afterCleanup
    }

    private func runChild(_ role: Child, in directory: URL) throws -> Never {
        let reader = AgentRuleCatalogStore(directory: directory, signatureCheck: { _ in })
        let installed = reader.installedBundleURL
        if role == .recover || role == .blockedRecovery {
            var restart = reader
            if role == .blockedRecovery {
                restart.beforeMutation = { if $0 == .quarantine { throw POSIXError(.EACCES) } }
            }
            let result = restart.load()
            let expected: AgentRuleCatalogSource = role == .recover ? .builtIn : .rejectedBundle(installed)
            guard result.0 == .builtIn, result.1 == expected, !result.2.isEmpty else { _exit(1) }
            _exit(74)
        }

        let approved = directory.appendingPathComponent("approved.bundle", isDirectory: true)
        let legacy = directory.appendingPathComponent("AgentRules.bundle", isDirectory: true)
        switch role {
        case .legacySource, .alternateSource, .beforeCopy, .afterCopy, .legacyBeforeFloor, .beforeCleanup, .afterCleanup:
            var writer = reader
            writer.beforeMutation = { step in
                switch (role, step) {
                case (.legacySource, .moveBundle), (.alternateSource, .moveBundle): _exit(75)
                case (.beforeCopy, .writePrevious): _exit(76)
                case (.afterCopy, .didWritePrevious): _exit(77)
                case (.legacyBeforeFloor, .writeFloor): _exit(78)
                case (.beforeCleanup, .commit), (.afterCleanup, .commit): throw POSIXError(.ENOSPC)
                case (.beforeCleanup, .removePrevious): _exit(79)
                case (.afterCleanup, .removeState): _exit(80)
                default: break
                }
            }
            try install(role == .legacySource ? legacy : approved, into: writer)
            _exit(5)
        default: break
        }
        let other = directory.appendingPathComponent("alternate.bundle", isDirectory: true)
        let bytes = try Data(contentsOf: other.appendingPathComponent(relative))
        let destination = installed.appendingPathComponent(relative)
        var writer = AgentRuleCatalogStore(directory: directory) { url in
            if role == .swapped, url == installed { try bytes.write(to: destination, options: .atomic) }
        }
        let ready = directory.appendingPathComponent("ready")
        writer.beforeMutation = { step in
            if step == .moveBundle {
                try Data(String(getpid()).utf8).write(to: ready, options: .atomic)
                guard try FileHandle.standardInput.read(upToCount: 1) == Data([1]) else { _exit(2) }
                if role == .beforeMove { _exit(71) }
            }
            if step == .writeFloor, role == .beforeFloor { _exit(72) }
            if step == .quarantine { throw POSIXError(.EACCES) }
        }
        do {
            try install(approved, into: writer)
        } catch AgentRuleCatalogStoreError.recoveryFailed(let original, let recovery) {
            guard role == .swapped, case AgentRuleCatalogStoreError.staleCatalog = original,
                  (recovery as? POSIXError)?.code == .EACCES else { _exit(3) }
            _exit(73)
        }
        _exit(4)
    }

    private func waitUntil(_ ready: () -> Bool) throws {
        let deadline = DispatchTime.now() + .seconds(15)
        while !ready() {
            guard DispatchTime.now() < deadline else { throw POSIXError(.ETIMEDOUT) }
            usleep(10_000)
        }
    }

    private func runProcess(_ role: Child, exitCode: Int32, paused: ((pid_t) throws -> Void)? = nil) throws {
        let process = Process()
        let developer = ProcessInfo.processInfo.environment["DEVELOPER_DIR"] ?? "/Applications/Xcode.app/Contents/Developer"
        process.executableURL = URL(fileURLWithPath: developer + "/usr/bin/xctest")
        process.arguments = ["-XCTest", "CleanNestCoreTests.RuleTransactionTests/testIndependentProcessInstallAndRecovery",
                             Bundle(for: RuleTransactionTests.self).bundlePath]
        var environment = ProcessInfo.processInfo.environment
        environment["CLEANNEST_TEST_RULE_PARENT"] = String(getpid())
        environment["CLEANNEST_TEST_RULE_ROLE"] = role.rawValue
        environment["CLEANNEST_TEST_RULE_ROOT"] = root.lastPathComponent
        process.environment = environment
        let input = Pipe()
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        defer {
            try? input.fileHandleForWriting.close()
            if process.isRunning { process.terminate() }
            process.waitUntilExit()
        }
        let pid = process.processIdentifier
        XCTAssertNotEqual(pid, getpid())
        if let paused {
            let ready = root.appendingPathComponent("ready")
            try waitUntil { !process.isRunning || fm.fileExists(atPath: ready.path) }
            XCTAssertTrue(process.isRunning)
            XCTAssertEqual(try Data(contentsOf: ready), Data(String(pid).utf8))
            try paused(pid)
            try fm.removeItem(at: ready)
            try input.fileHandleForWriting.write(contentsOf: Data([1]))
        }
        try waitUntil { !process.isRunning }
        process.waitUntilExit()
        XCTAssertEqual(process.terminationReason, .exit)
        XCTAssertEqual(process.terminationStatus, exitCode)
        print("RuleProcess parent=\(getpid()) child=\(pid) role=\(role.rawValue) exit=\(process.terminationStatus)")
    }

    func testIndependentProcessInstallAndRecovery() throws {
        let env = ProcessInfo.processInfo.environment
        if env["CLEANNEST_TEST_RULE_PARENT"] == String(getppid()),
           let role = Child(rawValue: env["CLEANNEST_TEST_RULE_ROLE"] ?? ""),
           let name = env["CLEANNEST_TEST_RULE_ROOT"], UUID(uuidString: name) != nil {
            // _exit skips XCTest teardown. Drop only our empty, private fixture.
            try fm.removeItem(at: root)
            try runChild(role, in: fm.temporaryDirectory.appendingPathComponent(name, isDirectory: true))
        }
        let incoming = try source("乙", 20, filename: "approved")
        _ = try source("丙", 30, filename: "alternate")
        for (role, code) in [(Child.beforeMove, Int32(71)), (.beforeFloor, 72), (.swapped, 73)] {
            var marker = Data()
            try runProcess(role, exitCode: code) { [self] pid in
                marker = try Data(contentsOf: state)
                XCTAssertTrue(String(decoding: marker, as: UTF8.self).contains("installing"))
                let anchor = try inode(lockFile)
                let fd = open(lockFile.path, O_RDWR | O_NOFOLLOW | O_CLOEXEC)
                guard fd >= 0 else { throw POSIXError(.EBADF) }
                defer { close(fd) }
                let attempt = flock(fd, LOCK_EX | LOCK_NB)
                let code = errno
                XCTAssertEqual(attempt, -1)
                XCTAssertEqual(code, EWOULDBLOCK)
                let result = store().load()
                XCTAssertEqual(result.0, .builtIn)
                XCTAssertEqual(result.1, .rejectedBundle(target))
                XCTAssertFalse(result.2.isEmpty)
                XCTAssertThrowsError(try store().reset())
                XCTAssertThrowsError(try install(incoming, into: store()))
                XCTAssertEqual(try inode(lockFile), anchor)
                XCTAssertEqual(try Data(contentsOf: state), marker)
                for url in [floor, target] { XCTAssertFalse(fm.fileExists(atPath: url.path)) }
                print("RuleBarrier reader=\(getpid()) writer=\(pid) inode=\(anchor) installing=unchanged move=paused flock=EWOULDBLOCK")
            }
            XCTAssertEqual(try Data(contentsOf: state), marker)
            XCTAssertFalse(fm.fileExists(atPath: floor.path))
            if role == .beforeMove {
                XCTAssertFalse(fm.fileExists(atPath: target.path))
            } else {
                XCTAssertEqual(try store().inspect(source: target).revision, role == .swapped ? "丙" : "乙")
            }
            if role == .swapped {
                for _ in 0..<2 {
                    try runProcess(.blockedRecovery, exitCode: 74)
                    XCTAssertEqual(try Data(contentsOf: state), marker)
                    XCTAssertEqual(try store().inspect(source: target).revision, "丙")
                    XCTAssertFalse(fm.fileExists(atPath: floor.path))
                }
            }
            try runProcess(.recover, exitCode: 74)
            XCTAssertEqual(store().load().0, .builtIn)
            for url in [target, legacyTarget, state, floor] { XCTAssertFalse(fm.fileExists(atPath: url.path)) }
            let approved = try install(incoming, into: store())
            XCTAssertEqual(store().load().0, approved)
            XCTAssertEqual(approved.revision, "乙")
            try store().reset()
        }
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

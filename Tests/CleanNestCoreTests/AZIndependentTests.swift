import AppKit
import CleanNestMutation
import XCTest

@testable import CleanNest
@testable import CleanNestCore

final class AZIndependentTests: XCTestCase {
    func tmp() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return root
    }

    func testSameIDAfterReload() async throws {
        let root = try tmp()
        let l = root.appendingPathComponent("L")
        let trash = root.appendingPathComponent(".Trash", isDirectory: true)
        let source = root.appendingPathComponent("cache")
        let dest = trash.appendingPathComponent("cache")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: false)
        try Data([1, 2, 3]).write(to: source)
        let candidate = CleanupCandidate(
            name: "cache", url: source, kind: .appCache, allocatedBytes: 3,
            modifiedAt: nil, isRecommended: false, detail: "test",
            fileIdentity: try CleanupFileIdentity.capture(at: source))

        let worker = CleanupLedgerWorker(location: { l })
        let (a, _) = await worker.begin([candidate])
        let before = try XCTUnwrap(a)
        try FileManager.default.moveItem(at: source, to: dest)
        let external = before.applying(
            outcomes: [.init(source: source, trashedURL: dest, errorDescription: nil)], trashDirectory: trash,
            freeBytesAfter: 123)
        XCTAssertEqual(external.liveRestorableItems().count, 1)
        let w = CleanupLedgerTransactions.shared.transact(.update(external, replacing: before), at: l)
        XCTAssertTrue(w.saved)
        let read = await worker.read(reload: true)
        XCTAssertEqual(read.snapshot.records, [external])
        let (_, revision) = await worker.complete(before, outcomes: [])
        let disk = try CleanupExecutionLedgerPersistence.load(from: l).snapshot
        XCTAssertFalse(revision.saved)
        XCTAssertEqual(revision.snapshot.records, [external])
        XCTAssertEqual(disk.records, [external])
        XCTAssertEqual(disk.records.first?.liveRestorableItems().count, 1)
        XCTAssertEqual(disk.records.first?.freeBytesAfter, 123)
    }

    func testCapPreservesLiveReceipt() async throws {
        let root = try tmp()
        let l = root.appendingPathComponent("L")
        let trash = root.appendingPathComponent(".Trash", isDirectory: true)
        let source = root.appendingPathComponent("cache")
        let dest = trash.appendingPathComponent("cache")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: false)
        try Data([1, 2, 3]).write(to: source)
        let candidate = CleanupCandidate(
            name: "cache", url: source, kind: .appCache, allocatedBytes: 3,
            modifiedAt: nil, isRecommended: false, detail: "test",
            fileIdentity: try CleanupFileIdentity.capture(at: source))
        let a = CleanupExecutionRecord(candidates: [candidate], freeBytesBefore: 42)
        try FileManager.default.moveItem(at: source, to: dest)
        let live = a.applying(
            outcomes: [.init(source: source, trashedURL: dest, errorDescription: nil)], trashDirectory: trash,
            freeBytesAfter: 44)
        XCTAssertEqual(live.liveRestorableItems().count, 1)
        var rows: [CleanupExecutionRecord] = []
        for n in 0..<99 {
            let file = root.appendingPathComponent("more-\(n)")
            let moved = trash.appendingPathComponent("more-\(n)")
            try Data([1, 2, 3]).write(to: file)
            let c = CleanupCandidate(
                name: "more", url: file, kind: .appCache, allocatedBytes: 3, modifiedAt: nil, isRecommended: false,
                detail: "test", fileIdentity: try CleanupFileIdentity.capture(at: file))
            let pending = CleanupExecutionRecord(candidates: [c], freeBytesBefore: 1)
            try FileManager.default.moveItem(at: file, to: moved)
            rows.insert(
                pending.applying(
                    outcomes: [.init(source: file, trashedURL: moved, errorDescription: nil)],
                    trashDirectory: trash, freeBytesAfter: 1), at: 0)
        }
        rows.append(live)
        XCTAssertEqual(rows.flatMap { $0.liveRestorableItems() }.count, 100)
        try Data([4, 5, 6]).write(to: source)
        let fresh = CleanupCandidate(
            name: "cache", url: source, kind: .appCache, allocatedBytes: 3, modifiedAt: nil, isRecommended: false,
            detail: "test", fileIdentity: try CleanupFileIdentity.capture(at: source))
        try CleanupExecutionLedgerPersistence.save(.init(records: rows), to: l)
        let worker = CleanupLedgerWorker(location: { l })
        let (newRecord, next) = await worker.begin([fresh])
        XCTAssertNil(newRecord)
        XCTAssertFalse(next.saved)
        let disk = try CleanupExecutionLedgerPersistence.load(from: l).snapshot
        XCTAssertTrue(disk.records.contains(live))
        XCTAssertEqual(disk.records, rows)
        XCTAssertEqual(disk.records.flatMap { $0.liveRestorableItems() }.count, 100)
    }

    @MainActor
    func testDisabledMenuNeverEscalatesNormalFiveMinuteTick() async {
        let store = AppStore(demoModeOverride: true)
        store.isMainWindowVisible = false
        store.desktopWidgetsEnabled = false
        store.proFloatingHUDEnabled = false
        store.thermalAutopilotEnabled = false
        store.thermalEscortActive = false
        store.thermalManualPercent = nil
        store.phase = .idle
        store.menuBarConfiguration.isEnabled = false
        store.menuBarConfiguration.showRuntimeGuardBadge = true
        XCTAssertTrue(store.quietMenuBar)
        let start = ContinuousClock.now
        let date = Date()
        store.nextQuietGuardRefresh = start.advanced(by: .seconds(300))
        for second in [60, 120, 180, 240, 300, 600] {
            let inspect = await store.requiresGuardInspection(
                pressure: .normal, swap: 0, temperature: 45, thermal: .nominal,
                sampledAt: date.addingTimeInterval(Double(second)), now: start.advanced(by: .seconds(second))
            )
            XCTAssertFalse(inspect, "second \(second)")
        }
        let hot = await store.requiresGuardInspection(
            pressure: .normal, swap: 0, temperature: 98, thermal: .critical,
            sampledAt: date.addingTimeInterval(601), now: start.advanced(by: .seconds(601))
        )
        XCTAssertTrue(hot)
    }

    @MainActor
    func testSameWindowSharesBudgetAcrossTwoHosts() throws {
        _ = NSApplication.shared
        let rect = NSRect(x: 0, y: 0, width: 32, height: 32)
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: true)
        defer {
            window.contentView = nil
            window.orderOut(nil)
        }
        let first = MotionHost(frame: rect)
        let second = MotionHost(frame: rect)
        window.contentView?.addSubview(first)
        window.contentView?.addSubview(second)
        let owner = WindowMotion.attach(first, to: window)
        XCTAssertTrue(WindowMotion.attach(second, to: window) === owner)
        var costs: [Double] = []
        owner.countRender = { _, cost in costs.append(cost) }
        owner.prepare(first, milliseconds: 1.4)
        owner.measured(first, milliseconds: 0.1)
        XCTAssertFalse(owner.breaker.tripped)
        owner.prepare(second, milliseconds: 1.4)
        owner.measured(second, milliseconds: 0.1)
        XCTAssertEqual(costs, [1.5, 3])
        XCTAssertTrue(owner.breaker.tripped)
    }

    @MainActor
    func testDefaultDescriptorDeadlinePreservesSharedWork() async {
        let store = AppStore(demoModeOverride: true)
        await store.activeLocalModelDescriptorsRefreshTask?.value
        let predecessor = Task<Void, Never> { try? await Task.sleep(for: .seconds(12)) }
        defer { predecessor.cancel() }
        store.activeLocalModelDescriptorsRefreshTask = predecessor
        let start = ContinuousClock.now
        let result = await store.refreshActiveLocalModelDescriptorsNow()
        let elapsed = start.duration(to: .now)
        XCTAssertNil(result)
        XCTAssertGreaterThanOrEqual(elapsed, .seconds(3))
        XCTAssertLessThan(elapsed, .seconds(5))
        XCTAssertFalse(predecessor.isCancelled)
    }

    @MainActor
    func testReplacementCancelsPredecessorAndWaiterReturnsLatestDescriptors() async throws {
        let store = AppStore(demoModeOverride: true)
        await store.activeLocalModelDescriptorsRefreshTask?.value
        store.cachedActiveLocalModelDescriptors = [.init(modelID: "old")]
        let predecessor = Task<Void, Never> { try? await Task.sleep(for: .seconds(12)) }
        defer { predecessor.cancel() }
        store.activeLocalModelDescriptorsRefreshTask = predecessor
        let expected = ActiveLocalModelMatcher.descriptors(from: store.localModelRuntimeSnapshot)
        let waiter = Task { await store.refreshActiveLocalModelDescriptorsNow() }
        try await Task.sleep(for: .milliseconds(15))
        store.scheduleActiveLocalModelDescriptorsRefresh()
        let result = await waiter.value
        XCTAssertTrue(predecessor.isCancelled)
        XCTAssertNil(store.activeLocalModelDescriptorsRefreshTask)
        XCTAssertEqual(result, expected)
        XCTAssertEqual(result, store.cachedActiveLocalModelDescriptors)
    }
}

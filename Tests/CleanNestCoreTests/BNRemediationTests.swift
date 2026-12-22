import AppKit
import CleanNestMutation
import XCTest

@testable import CleanNest
@testable import CleanNestCore

final class BNRemediationTests: XCTestCase {
    private func fixture() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return root
    }

    func testFullLedgerProtectsPendingRowsAndOnlyEvictsClosedHistory() throws {
        let root = try fixture()
        let url = root.appendingPathComponent("ledger")
        let rows = (0..<100).map { CleanupExecutionRecord(candidates: [], freeBytesBefore: Int64($0)) }
        var disk = CleanupExecutionLedgerSnapshot(records: rows)
        try CleanupExecutionLedgerPersistence.save(disk, to: url)
        let original = try Data(contentsOf: url)
        let next = CleanupExecutionRecord(candidates: [], freeBytesBefore: 42)
        XCTAssertFalse(disk.insert(next))
        XCTAssertFalse(disk.update(next))
        XCTAssertFalse(CleanupLedgerTransactions.shared.transact(.begin(next), at: url).saved)
        XCTAssertEqual(try Data(contentsOf: url), original)
        let closed = rows[23].applying(outcomes: [], trashDirectory: root, freeBytesAfter: 44)
        XCTAssertTrue(CleanupLedgerTransactions.shared.transact(.update(closed, replacing: rows[23]), at: url).saved)
        let saved = CleanupLedgerTransactions.shared.transact(.begin(next), at: url)
        XCTAssertTrue(saved.saved)
        XCTAssertEqual(saved.snapshot.records, [next] + rows.filter { $0.id != closed.id })
        XCTAssertEqual(try CleanupExecutionLedgerPersistence.load(from: url).snapshot, saved.snapshot)
    }

    @MainActor
    func testWorkspaceStartupDefersValidationAndRejectsStaleAndSymlinkRoots() async throws {
        let root = try fixture()
        let allowed = root.appendingPathComponent("workspace", isDirectory: true)
        let link = root.appendingPathComponent("link", isDirectory: true)
        try FileManager.default.createDirectory(at: allowed, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: allowed)
        let store = AppStore(demoModeOverride: true)
        store.optedInWorkspaceRoots = []
        store.loadWorkspaceRoots([allowed.path, link.path, "/"])
        XCTAssertTrue(store.optedInWorkspaceRoots.isEmpty)
        await store.workspaceValidationTask?.value
        XCTAssertEqual(store.optedInWorkspaceRoots, [allowed.standardizedFileURL])
        store.loadWorkspaceRoots([allowed.path])
        store.removeOptedInWorkspaceRoot(allowed)
        await store.workspaceValidationTask?.value
        XCTAssertTrue(store.optedInWorkspaceRoots.isEmpty)
        store.addOptedInWorkspaceRoots([allowed, link, allowed])
        await store.workspaceValidationTask?.value
        XCTAssertEqual(store.optedInWorkspaceRoots, [allowed.standardizedFileURL])
        XCTAssertTrue(store.workspaceRootFeedbackIsWarning)
    }

    @MainActor
    func testAlertWriteFailureIsVisibleBeforeFinalReceiptBarrier() async throws {
        let root = try fixture()
        let file = root.appendingPathComponent("file")
        try Data([1]).write(to: file)
        let suiteName = "CleanNest.BN.Tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(false, forKey: "automaticallyChecksForUpdates")
        defaults.set(false, forKey: "localModelMenuBarEnabled")
        let store = AppStore(settings: defaults, demoModeOverride: false)
        await store.historyLoadTask?.value
        store.enqueueAlertSave(destination: file.appendingPathComponent("alerts.json"))
        let saved = root.appendingPathComponent("alerts.json")
        store.systemAlertTimeline = .init(maximumEventCount: 117)
        store.enqueueAlertSave(destination: saved)
        let drained = expectation(description: "Final receipt and failure diagnostic")
        store.afterFinalReceiptWrite {
            XCTAssertFalse(store.lastAlertSaveFailure?.isEmpty ?? true)
            XCTAssertEqual(try? SystemAlertTimelinePersistence.load(from: saved).maximumEventCount, 117)
            drained.fulfill()
        }
        await fulfillment(of: [drained], timeout: 5)
        XCTAssertEqual(try Data(contentsOf: file), Data([1]))
    }

    func testIconSnapshotDoesNotReviveRemovedBundleFromCache() async throws {
        let app = try fixture().appendingPathComponent("Fixture.app", isDirectory: true)
        let cache = ApplicationIconCache()
        let request = ApplicationIconCache.Request.path(app.path)
        let absent = await cache.resolve(request)
        XCTAssertNil(absent)
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: false)
        let first = await cache.resolve(request)
        let cached = await cache.resolve(request)
        XCTAssertNotNil(first)
        XCTAssertTrue(first?.image === cached?.image)
        try FileManager.default.removeItem(at: app)
        let removed = await cache.resolve(request)
        XCTAssertNil(removed)
    }

    @MainActor
    func testStaticDesktopUsesHostSummaryUntilIncidentOrInteractiveDemand() async throws {
        let store = AppStore(demoModeOverride: true)
        store.isMainWindowVisible = false
        store.desktopWidgetsEnabled = true
        store.desktopWidgetShowGuardCard = true
        store.proFloatingHUDEnabled = false
        store.thermalAutopilotEnabled = false
        store.thermalEscortActive = false
        store.thermalManualPercent = nil
        store.phase = .idle
        store.menuBarConfiguration.isEnabled = true
        store.menuBarConfiguration.showRuntimeGuardBadge = true
        XCTAssertTrue(store.quietMenuBar)
        let start = ContinuousClock.now
        let date = Date()
        store.nextQuietGuardRefresh = start.advanced(by: .seconds(300))
        func action(_ offset: Int, _ thermal: NativeThermalState) async -> AppStore.GuardInspection {
            await store.guardInspection(pressure: .normal, swap: 0, temperature: 45, thermal: thermal,
                sampledAt: date.addingTimeInterval(Double(offset)), now: start.advanced(by: .seconds(offset)))
        }
        let minute = await action(60, .nominal)
        let badge = await action(300, .nominal)
        let heat = await action(301, .critical)
        XCTAssertEqual(minute, .none)
        XCTAssertEqual(badge, .summary)
        XCTAssertEqual(heat, .attribution)
        store.isMenuBarPopoverVisible = true
        XCTAssertFalse(store.quietMenuBar)
        let interactive = await action(302, .nominal)
        XCTAssertEqual(interactive, .attribution)
        let summary = await Task.detached { AppStore.desktopMemorySummary() }.value
        let vm = try XCTUnwrap(summary)
        XCTAssertGreaterThan(vm.generalAppsBytes, 0)
        XCTAssertEqual(vm.kernelWiredAndCompressedBytes, vm.wiredBytes + vm.compressedBytes)
        XCTAssertEqual(vm.localModelRuntimeBytes + vm.agentAndMCPBytes + vm.containersAndVMsBytes, 0)
        XCTAssertEqual(vm.generalAppsBytes + vm.kernelWiredAndCompressedBytes + vm.freeAndReclaimableBytes, vm.totalPhysicalBytes)
    }

    @MainActor
    func testPreCanvasWorkCombinesWithPaintAndResetsAtNextWindowCommit() async throws {
        _ = NSApplication.shared
        let rect = NSRect(x: 0, y: 0, width: 32, height: 32)
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: true)
        defer { window.contentView = nil; window.orderOut(nil) }
        let host = MotionHost(frame: rect)
        window.contentView = host
        let owner = WindowMotion.attach(host, to: window)
        let first = owner.frameGeneration
        owner.measured(host, milliseconds: 1.4)
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertGreaterThan(owner.frameGeneration, first)
        var clock = 0.0
        let preparation = MotionPreparation(now: { clock }) {
            clock += 0.0016
            return [1, 2]
        }
        XCTAssertEqual(preparation.value, [1, 2])
        host.accountPreparation(preparation.milliseconds)
        XCTAssertFalse(owner.breaker.tripped)
        owner.measured(host, milliseconds: 1.2)
        XCTAssertTrue(owner.breaker.tripped)
    }

    @MainActor
    func testDescriptorReplacementDoesNotWaitForCancelledDetachedIO() async throws {
        let store = AppStore(demoModeOverride: true)
        await store.activeLocalModelDescriptorsRefreshTask?.value
        let blockedIO = Task.detached { try? await Task.sleep(for: .seconds(10)) }
        defer { blockedIO.cancel() }
        let predecessor = Task<Void, Never> { _ = await blockedIO.value }
        store.activeLocalModelDescriptorsRefreshTask = predecessor
        let expected = ActiveLocalModelMatcher.descriptors(from: store.localModelRuntimeSnapshot)
        let waiter = Task { await store.refreshActiveLocalModelDescriptorsNow(timeout: .seconds(1)) }
        try await Task.sleep(for: .milliseconds(15))
        store.scheduleActiveLocalModelDescriptorsRefresh()
        let latest = await waiter.value
        XCTAssertEqual(latest, expected)
        XCTAssertTrue(predecessor.isCancelled)
        XCTAssertFalse(blockedIO.isCancelled)
    }

    func testStrictAuditRejectsWideSpecifierMismatchUnknownConversionAndMissingInput() throws {
        let root = try fixture()
        let catalog = root.appendingPathComponent("catalog.xcstrings")
        let source = root.appendingPathComponent("fixture.swift")
        let tool = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Tools/LocalizationAudit.swift")
        func audit(_ specifier: String, _ translation: String, path: Bool = true) throws -> Int32 {
            let key = "字符 " + specifier
            let values = ["en": "Character " + translation, "zh-Hans": key, "zh-Hant": key]
            let units = values.mapValues { ["stringUnit": ["value": $0, "state": "translated"]] }
            let content: [String: Any] = ["sourceLanguage": "zh-Hans", "strings": [key: ["localizations": units]]]
            try JSONSerialization.data(withJSONObject: content).write(to: catalog)
            try "let t = \"\(key)\"".write(to: source, atomically: true, encoding: .utf8)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/swift")
            process.arguments = [tool.path, catalog.path] + (path ? [source.path] : []) + ["--strict-source"]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        }
        XCTAssertEqual(try audit("%C", "%S"), 1)
        XCTAssertEqual(try audit("%C %S %%", "%C %S %%"), 0)
        XCTAssertEqual(try audit("%Q", "%Q"), 1)
        XCTAssertEqual(try audit("%~", "%~"), 1)
        XCTAssertEqual(try audit("% 5.2f", "% 5.1f"), 1)
        XCTAssertEqual(try audit("%2$*1$S 100% 只读", "%2$*1$S 100% read-only"), 0)
        XCTAssertEqual(try audit("%C", "%C", path: false), 1)
    }
}

import AppKit
import XCTest
import Combine
@testable import CleanNest
@testable import CleanNestCore
import CleanNestMutation

final class RCRemediationTests: XCTestCase {
    private var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private func temporaryDirectory() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return root
    }

    func testFailedBeginAtFixedPathReloadsAndPreservesExternalRecord() async throws {
        let root = try temporaryDirectory()
        let url = root.appendingPathComponent("L")
        let worker = CleanupLedgerWorker(location: { url })
        let initial = await worker.read()
        XCTAssertTrue(initial.saved)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        let (record, failed) = await worker.begin([])
        XCTAssertNil(record)
        XCTAssertFalse(failed.saved)
        try FileManager.default.moveItem(at: url, to: root.appendingPathComponent("old"))
        let external = CleanupExecutionRecord(candidates: [], freeBytesBefore: 42)
        try CleanupExecutionLedgerPersistence.save(.init(records: [external]), to: url)
        let loaded = await worker.read(reload: true)
        XCTAssertEqual(loaded.snapshot.records, [external])
        let (newRecord, next) = await worker.begin([])
        XCTAssertTrue(next.saved)
        let added = try XCTUnwrap(newRecord)
        XCTAssertEqual(try CleanupExecutionLedgerPersistence.load(from: url).snapshot.records, [added, external])
    }

    func testFailedCompletionMergesOnlyPendingIDAfterIndependentWrite() async throws {
        let root = try temporaryDirectory()
        let url = root.appendingPathComponent("L")
        let worker = CleanupLedgerWorker(location: { url })
        let (record, _) = await worker.begin([])
        let pending = try XCTUnwrap(record)
        let damaged = Data("invalid JSON".utf8)
        try damaged.write(to: url)
        let (completed, failed) = await worker.complete(pending, outcomes: [])
        XCTAssertFalse(failed.saved)
        XCTAssertEqual(try Data(contentsOf: url), damaged)
        let external = CleanupExecutionRecord(candidates: [], freeBytesBefore: 23)
        try CleanupExecutionLedgerPersistence.save(.init(records: [external, pending]), to: url)
        let (_, result) = await worker.begin([])
        XCTAssertTrue(result.saved)
        let records = try CleanupExecutionLedgerPersistence.load(from: url).snapshot.records
        XCTAssertEqual(records.count, 3)
        XCTAssertTrue(records.contains(completed))
        XCTAssertTrue(records.contains(external))
    }

    func testConflictingCompletionBlocksLaterBeginAndPreservesDiskBytes() async throws {
        let url = try temporaryDirectory().appendingPathComponent("L")
        let worker = CleanupLedgerWorker(location: { url })
        let (started, _) = await worker.begin([])
        let pending = try XCTUnwrap(started)
        let conflict = CleanupExecutionRecord(id: pending.id, candidates: [], freeBytesBefore: -1)
        try CleanupExecutionLedgerPersistence.save(.init(records: [conflict]), to: url)
        let prior = try Data(contentsOf: url)
        let (_, result) = await worker.complete(pending, outcomes: [])
        XCTAssertFalse(result.saved)
        let next = await worker.begin([])
        XCTAssertNil(next.0)
        XCTAssertFalse(next.1.saved)
        XCTAssertEqual(try Data(contentsOf: url), prior)
    }

    func testConcurrentLedgerWritersRetainIndependentIDsAndRejectCorruption() async throws {
        let url = try temporaryDirectory().appendingPathComponent("shared")
        let ids = await withTaskGroup(of: String?.self, returning: [String].self) { group in
            for _ in 0..<12 {
                group.addTask { await CleanupLedgerWorker(location: { url }).begin([]).0?.id }
            }
            var ids: [String] = []
            for await id in group { if let id { ids.append(id) } }
            return ids
        }
        XCTAssertEqual(ids.count, 12)
        XCTAssertEqual(Set(try CleanupExecutionLedgerPersistence.load(from: url).snapshot.records.map(\.id)), Set(ids))
        let original = Data("unreadable ledger".utf8)
        try original.write(to: url)
        let rejected = await CleanupLedgerWorker(location: { url }).begin([])
        XCTAssertNil(rejected.0)
        XCTAssertFalse(rejected.1.saved)
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    @MainActor
    func testUnrecordedCleanupWarningHasNoRestoreLink() async throws {
        let store = AppStore(demoModeOverride: true)
        for title in ["清理孤立应用残留", "单项复核清理"] {
            let root = try temporaryDirectory()
            let source = root.appendingPathComponent("cache")
            let trash = root.appendingPathComponent(".Trash", isDirectory: true)
            let destination = trash.appendingPathComponent("cache")
            let ledger = root.appendingPathComponent("L")
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: false)
            try Data([1, 2, 3]).write(to: source)
            let candidate = CleanupCandidate(name: "fixture", url: source, kind: .appCache, allocatedBytes: 3,
                modifiedAt: nil, isRecommended: false, detail: "fixture",
                fileIdentity: try CleanupFileIdentity.capture(at: source))
            let worker = CleanupLedgerWorker(location: { ledger })
            let (pending, _) = await worker.begin([candidate])
            let record = try XCTUnwrap(pending)
            try FileManager.default.moveItem(at: source, to: destination)
            let moved = record.applying(outcomes: [.init(source: source, trashedURL: destination, errorDescription: nil)],
                                        trashDirectory: trash, freeBytesAfter: 0)
            XCTAssertEqual(moved.items.first?.status, .movedToTrash)
            try Data("corrupt".utf8).write(to: ledger)
            let result = await worker.update(moved, replacing: record)
            XCTAssertFalse(result.saved)
            store.publishLedger(result)
            let warning = store.warnUnrecordedCleanup(moved, title: title)
            XCTAssertEqual(store.activities.first?.affectedItems, 1)
            XCTAssertTrue(FileManager.default.fileExists(atPath: destination.path))
            XCTAssertEqual(store.phase, .warning(warning))
            let entry = try XCTUnwrap(store.activities.first)
            XCTAssertEqual(entry.title, title)
            XCTAssertEqual(entry.outcome, .partial)
            XCTAssertEqual(entry.detail, warning)
            XCTAssertNil(entry.executionID)
            XCTAssertFalse(warning.contains("已记账"))
            XCTAssertFalse(warning.contains("可恢复"))
        }
    }

    @MainActor
    func testCapsuleRejectsDelayedPreSleepNominalAfterWake() async {
        func sample(_ time: Date, _ state: NativeThermalState) -> NativeMonitorSample {
            NativeMonitorSample(sampledAt: time, cpuUsage: nil, memoryUsedPercent: nil,
                memoryUsedBytes: nil, memoryTotalBytes: nil, memoryPressureLevel: .normal, diskUsedPercent: nil,
                diskFreeBytes: nil, networkDownloadBytesPerSecond: nil, networkUploadBytesPerSecond: nil,
                networkInterfaceName: nil, gpuUsage: nil, gpuRendererUsage: nil, gpuTilerUsage: nil,
                temperatureCelsius: 47, temperatureSource: nil, fanRPM: 0, fanCount: 1, thermalState: state)
        }
        let store = AppStore(demoModeOverride: true)
        let time = Date()
        let alarm = time.addingTimeInterval(-20)
        store.nativeMonitorSample = sample(alarm, .critical)
        let delayed = sample(time.addingTimeInterval(-10), .nominal)
        let model = CapsuleReadoutModel(store)
        XCTAssertEqual(model.value.mode, .critical)
        var environment = MotionEnvironment()
        environment.screenAsleep = true
        model.updateSleep(environment)
        environment.screenAsleep = false
        model.updateSleep(environment)
        XCTAssertEqual(model.sleepGeneration, 1)
        store.nativeMonitorSamplePublisher.send(delayed)
        let first = sample(time.addingTimeInterval(1), .fair)
        store.nativeMonitorSamplePublisher.send(first)
        store.nativeMonitorSamplePublisher.send(first)
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        XCTAssertEqual(model.value.mode, .critical)
        XCTAssertEqual(model.value.alarmTime, alarm)
        store.nativeMonitorSamplePublisher.send(sample(time.addingTimeInterval(2), .nominal))
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        XCTAssertFalse(model.value.mode.alarm)
    }

    @MainActor
    func testSystemAndScreenSleepInvalidateInflightNativeSamples() {
        let store = AppStore(demoModeOverride: true)
        let before = store.sleepGeneration
        store.setMonitorSleep(display: true)
        store.setMonitorSleep(system: true)
        store.setMonitorSleep(display: false)
        XCTAssertEqual(store.sleepGeneration, before + 2)
        XCTAssertFalse(store.acceptsNativeSample(at: Date(), generation: store.sleepGeneration))
        store.setMonitorSleep(system: false)
        XCTAssertFalse(store.acceptsNativeSample(at: Date(), generation: before))
        XCTAssertFalse(store.acceptsNativeSample(at: .distantPast, generation: store.sleepGeneration))
        XCTAssertTrue(store.acceptsNativeSample(at: Date(), generation: store.sleepGeneration))
        var state = CapsuleThermalState()
        state.observe(.critical, at: Date().addingTimeInterval(-5))
        state.setSleeping(true)
        state.setSleeping(false)
        XCTAssertFalse(state.observe(.nominal, at: Date(), generation: 0))
        XCTAssertEqual(state.normalCount, 0)
    }

    @MainActor
    func testStartupHistoryPreservesNewEventsAndExplicitClears() {
        let store = AppStore(demoModeOverride: true)
        let old = ActivityEntry(title: "old", detail: "old", outcome: .success, bytes: 7)
        let new = ActivityEntry(title: "new", detail: "new", outcome: .success, bytes: 3)
        store.activities = [new]
        store.startupEntries = [new]
        store.publishHistory(.init(activities: [old]))
        XCTAssertEqual(store.activities, [new, old])
        XCTAssertEqual(store.activityLifetimeTotals, ActivityLifetimeTotals(entries: [new, old]))
        store.activities = []
        store.clearedStartupActivities = true
        store.resetStartupTotals = true
        store.activityLifetimeTotals = .init()
        store.publishHistory(.init(activities: [old]))
        XCTAssertTrue(store.activities.isEmpty)
        XCTAssertEqual(store.activityLifetimeTotals, .init())
    }

    @MainActor
    func testOrderedWriterDrainsFinalVersionOffMainAndPathsRefresh() async throws {
        let url = try temporaryDirectory().appendingPathComponent("ordered")
        let queue = DispatchQueue(label: "test.serial")
        let absent = await PathPresence.first(in: [url.path])
        XCTAssertNil(absent)
        queue.async {
            Thread.sleep(forTimeInterval: 0.02)
            try? Data("old".utf8).write(to: url)
        }
        queue.async { try? Data("final".utf8).write(to: url, options: .atomic) }
        let (isMain, bytes) = await queue.readOrdered { (Thread.isMainThread, try? Data(contentsOf: url)) }
        XCTAssertFalse(isMain)
        XCTAssertEqual(bytes, Data("final".utf8))
        let path = await PathPresence.first(in: [url.path])
        XCTAssertEqual(path, url.path)
        let snapshot = await PathPresence.inspectModel(path: url.path + ".missing", catalog: LocalModelCatalog())
        XCTAssertFalse(snapshot.exists)
        XCTAssertNil(snapshot.descriptor)
    }

    @MainActor
    func testTerminationReplyWaitsForFinalAlertSnapshot() async throws {
        let store = AppStore(demoModeOverride: true)
        let url = try temporaryDirectory().appendingPathComponent("alerts.json")
        store.receiptWrites.async {
            Thread.sleep(forTimeInterval: 0.025)
            try? SystemAlertTimelinePersistence.save(.init(maximumEventCount: 60), to: url)
        }
        store.receiptWrites.async {
            try? SystemAlertTimelinePersistence.save(.init(maximumEventCount: 120), to: url)
        }
        let drained = expectation(description: "Final alert write finished")
        store.afterFinalReceiptWrite {
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertEqual(try? SystemAlertTimelinePersistence.load(from: url).maximumEventCount, 120)
            drained.fulfill()
        }
        await fulfillment(of: [drained], timeout: 2)
    }

    @MainActor
    func testQuietMenuBarResumesForVisibleConsumersAndActiveJobs() {
        let store = AppStore(demoModeOverride: true)
        store.isMainWindowVisible = false
        store.desktopWidgetsEnabled = false
        store.proFloatingHUDEnabled = false
        store.thermalAutopilotEnabled = false
        store.thermalEscortActive = false
        store.thermalManualPercent = nil
        store.phase = .idle
        XCTAssertTrue(store.quietMenuBar)
        store.isMenuBarPopoverVisible = true
        XCTAssertFalse(store.quietMenuBar)
        store.isMenuBarPopoverVisible = false
        store.modelPopoverVisible = true
        XCTAssertFalse(store.quietMenuBar)
        store.modelPopoverVisible = false
        store.isMainWindowVisible = true
        XCTAssertFalse(store.quietMenuBar)
        store.isMainWindowVisible = false
        store.phase = .scanning("test")
        XCTAssertFalse(store.quietMenuBar)
        store.phase = .idle
        store.thermalEscortActive = true
        XCTAssertFalse(store.quietMenuBar)
        store.thermalEscortActive = false
        store.proModelVaultIsScanning = true
        XCTAssertFalse(store.quietMenuBar)
        store.proModelVaultIsScanning = false
        XCTAssertTrue(store.quietMenuBar)
    }

    @MainActor
    func testMinuteTickDefersEnumerationButEscalatesOnHeatAndDemand() async {
        let store = AppStore(demoModeOverride: true)
        store.isMainWindowVisible = false
        store.desktopWidgetsEnabled = false
        store.proFloatingHUDEnabled = false
        store.thermalAutopilotEnabled = false
        store.thermalEscortActive = false
        store.thermalManualPercent = nil
        store.phase = .idle
        store.menuBarConfiguration.showRuntimeGuardBadge = true
        let start = ContinuousClock.now
        store.nextQuietGuardRefresh = start.advanced(by: .seconds(300))
        let date = Date()
        func shouldInspect(_ seconds: Int, _ thermal: NativeThermalState) async -> Bool {
            await store.requiresGuardInspection(pressure: .normal, swap: 0, temperature: 45,
                thermal: thermal, sampledAt: date.addingTimeInterval(Double(seconds)),
                now: start.advanced(by: .seconds(seconds)))
        }
        for second in [60, 120, 180, 240] {
            let inspect = await shouldInspect(second, .nominal)
            XCTAssertFalse(inspect)
        }
        let periodic = await shouldInspect(300, .nominal)
        XCTAssertTrue(periodic)
        let urgent = await shouldInspect(360, .critical)
        XCTAssertTrue(urgent)
        store.isMenuBarPopoverVisible = true
        let visible = await shouldInspect(361, .nominal)
        XCTAssertTrue(visible)
    }

    func testFrameClockCoalescesHighFrequencyRetargetsAndReservesLastFrame() {
        for screen in [60, 120] {
            let limit = min(60, screen)
            var clock = MotionFrameClock()
            var submitted: [Double] = []
            for tick in 0...250 {
                let now = Double(tick) / 1000
                if clock.submit(now: now, fps: limit, deadline: 0.25) { submitted.append(now) }
            }
            clock.finish(now: 0.25)
            submitted.append(0.25)
            XCTAssertGreaterThan(submitted.count, 10)
            XCTAssertLessThanOrEqual(submitted.count, 16)
            for (first, last) in zip(submitted, submitted.dropFirst()) {
                XCTAssertGreaterThanOrEqual(last - first, 1 / Double(limit) - 1e-10)
            }
            XCTAssertFalse(clock.submit(now: 0.258, fps: limit, deadline: 0.5))
        }
    }

    @MainActor
    func testOffscreenAppKitCanvasMeasuresTerminalDrawAfterRelease() throws {
        _ = NSApplication.shared
        let bounds = NSRect(x: 0, y: 0, width: 32, height: 32)
        let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: true)
        defer { window.contentView = nil; window.orderOut(nil) }
        let host = MotionCanvas<Int>.Layer(frame: bounds)
        window.contentView = host
        let owner = WindowMotion.attach(host, to: window)
        var totals: [Double] = []
        owner.countRender = { _, cost in totals.append(cost) }
        var painted: [Double] = []
        host.model = MotionCanvas(unit: .overview, value: 1) { context, size, _, _, progress in
            painted.append(progress)
            context.fill(CGRect(origin: .zero, size: size))
        }
        let bitmap = try XCTUnwrap(CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let previous = NSGraphicsContext.current
        defer { NSGraphicsContext.current = previous }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: bitmap, flipped: true)
        owner.prepare(host, milliseconds: 1.6)
        host.progress = 1
        XCTAssertFalse(owner.isPlaying(host))
        host.draw(bounds)
        XCTAssertFalse(window.isVisible)
        XCTAssertEqual(painted, [1])
        XCTAssertEqual(totals.count, 1)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(totals.first), 1.6)
    }

    func testFrameBudgetIncludesPreparationAndTerminalPaintAtThreshold() {
        var cost = MotionFrameCost()
        var breaker = MotionCircuitBreaker()
        cost.add(1.1)
        cost.add(0.5)
        let frame = cost.finish(paint: 1.2)
        XCTAssertEqual(frame, 2.8, accuracy: 0.00001)
        breaker.record(milliseconds: frame)
        XCTAssertTrue(breaker.tripped)
        XCTAssertEqual(cost.milliseconds, 0)
        breaker.reenter()
        breaker.record(milliseconds: cost.finish(paint: 2.49))
        XCTAssertFalse(breaker.tripped)
        breaker.cancel()
        cost.add(1.0)
        breaker.record(milliseconds: cost.finish(paint: 1.5))
        XCTAssertTrue(breaker.tripped)
    }

    func testPriorVolumeReceiptCannotColorBlockedOrDifferentOperation() {
        let operation = UUID()
        let receipt = VolumeReceipt(volume: "V", group: "A", operation: operation, copies: 1, delta: 64)
        func plan(_ id: String, blocked: Bool, op: UUID) -> SameVolumeSpacePlan {
            let input = SameVolumeSpaceGroupInput(id: id, displayName: id, sourceVolumeUUID: "V",
                duplicateVolumeUUIDs: ["V"], isAPFSVolume: true, anyFileInUse: blocked,
                anyFileChangedSinceScan: false, logicalBytes: 1024, estimatedShareableUpperBoundBytes: 512,
                replicaCount: 2)
            return SameVolumeModelSpacePlanner.buildPlan(groups: [input], ledgerWritable: true, planID: op.uuidString)
        }
        let blocked = plan("B", blocked: true, op: UUID())
        XCTAssertEqual(blocked.eligibleGroups.count, 0)
        XCTAssertEqual(blocked.blockedGroups.count, 1)
        XCTAssertFalse(receipt.matches(blocked))
        XCTAssertFalse(receipt.matches(plan("A", blocked: true, op: operation)))
        XCTAssertFalse(receipt.matches(plan("A", blocked: false, op: UUID())))
        XCTAssertFalse(receipt.matches(plan("B", blocked: false, op: operation)))
        XCTAssertTrue(receipt.matches(plan("A", blocked: false, op: operation)))
    }

    @MainActor
    func testDescriptorTimeoutAndCallerCancellationLeaveSharedWorkRunning() async throws {
        let store = AppStore(demoModeOverride: true)
        await store.activeLocalModelDescriptorsRefreshTask?.value
        store.activeLocalModelDescriptorsGeneration &+= 1
        let shared = Task<Void, Never> { try? await Task.sleep(for: .seconds(15)) }
        defer { shared.cancel() }
        store.activeLocalModelDescriptorsRefreshTask = shared
        let start = ContinuousClock.now
        let timedOut = await store.refreshActiveLocalModelDescriptorsNow(timeout: .milliseconds(30))
        XCTAssertNil(timedOut)
        XCTAssertLessThan(start.duration(to: .now), .seconds(1))
        let waiter = Task { await store.refreshActiveLocalModelDescriptorsNow(timeout: .seconds(10)) }
        try await Task.sleep(for: .milliseconds(10))
        waiter.cancel()
        let cancelled = await waiter.value
        XCTAssertNil(cancelled)
        XCTAssertLessThan(start.duration(to: .now), .seconds(1))
        XCTAssertFalse(shared.isCancelled)
    }

    func testOverviewVisibleSummaryDeduplicatesAndUrgencyInterruptsSameRequest() {
        let a = OverviewMotionSummary(request: "a", visible: ["2", "1 MB"], urgent: false)
        let b = OverviewMotionSummary(request: "b", visible: a.visible, urgent: false)
        let c = OverviewMotionSummary(request: "c", visible: ["3", "2 MB"], urgent: false)
        let alarm = OverviewMotionSummary(request: "c", visible: c.visible, urgent: true)
        XCTAssertFalse(b.shouldAnimate(from: a))
        XCTAssertTrue(c.shouldAnimate(from: b))
        XCTAssertNotEqual(alarm, c)
        XCTAssertFalse(alarm.shouldAnimate(from: c))
    }

    func testViewRenderingUsesSnapshotsAndBackgroundPersistence() throws {
        func source(_ name: String) throws -> String {
            try String(contentsOf: repository.appendingPathComponent("Sources/CleanNest/\(name).swift"), encoding: .utf8)
        }
        for name in ["SettingsView", "AgentWorkspaceView"] {
            XCTAssertFalse(try source(name).contains("FileManager.default"), name)
            XCTAssertTrue(try source(name).contains("PathPresence."), name)
        }
        let systemData = try source("SystemDataView")
        XCTAssertTrue(systemData.contains("await Self.storage.readOrdered"))
        XCTAssertTrue(systemData.contains("Self.storage.async"))
        XCTAssertTrue(systemData.contains("loadGeneration == generation"))
        let workspace = try source("AppStore+AgentWorkspace")
        XCTAssertTrue(workspace.contains("await prepareAgentRecoveryRecords(force: true)"))
        XCTAssertTrue(workspace.contains("recoveryLoadID == request"))
        let pro = try source("AppStore+ProCockpit")
        for operation in ["let data = asJSON ?", "let data = try Data(contentsOf: url)"] {
            let marker = try XCTUnwrap(pro.range(of: operation))
            XCTAssertTrue(pro[..<marker.lowerBound].suffix(100).contains("await Task.detached"))
        }
    }

    func testStaticSurfacesHaveNoBusinessClockOrTransitionAndKeepSafetyTimer() throws {
        func text(_ name: String) throws -> String {
            try String(contentsOf: repository.appendingPathComponent("Sources/CleanNest/\(name).swift"), encoding: .utf8)
        }
        for file in ["DiskAnalyzeView", "AgentWorkspaceView", "SystemViews", "ADEEfficiencySection",
                     "ThermalControlStrip", "ThermalSettingsSection", "WindowMotion"] {
            let source = try text(file)
            XCTAssertFalse(source.contains("BusinessClock"), file)
            XCTAssertFalse(source.contains("TimelineView("), file)
            XCTAssertFalse(source.contains(".transition("), file)
        }
        XCTAssertFalse(try text("DesignSystem").contains("ceramicHeroBorder"))
        XCTAssertTrue(try text("AppStore+Lifecycle").contains("thermalExpiryTask"))
        XCTAssertTrue(try text("ThermalControlStrip").contains("租约到期时间"))
        XCTAssertTrue(try text("ADEEfficiencySection").contains("元数据统计开始于"))
    }

    func testCatalogHasExplicitTrilingualUnitsAndAccurateSystemTerminology() throws {
        let data = try Data(contentsOf: repository.appendingPathComponent("Resources/Localizable.xcstrings"))
        let catalog = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let entries = try XCTUnwrap(catalog["strings"] as? [String: [String: Any]])
        XCTAssertGreaterThan(entries.count, 6000)
        var english: [String] = []
        for (key, entry) in entries {
            let translations = try XCTUnwrap(entry["localizations"] as? [String: [String: [String: String]]])
            for language in ["zh-Hans", "en", "zh-Hant"] {
                let unit = try XCTUnwrap(translations[language]?["stringUnit"], "\(language) \(key)")
                XCTAssertEqual(unit["state"], "translated")
                XCTAssertFalse((unit["value"] ?? "").isEmpty, key)
                if language == "en" { english.append(unit["value"] ?? "") }
            }
        }
        let text = english.joined(separator: "\n").lowercased()
        for wrong in ["app ontology", "application ontology", "previous process", "suspended mirror images", "hot escort"] {
            XCTAssertFalse(text.contains(wrong), wrong)
        }
        for correct in ["app bundle", "parent process", "dangling images", "time at stable frequency under thermal protection"] {
            XCTAssertTrue(text.contains(correct), correct)
        }
    }

    func testLocalizationAuditSingleFileEmptyDirectoryAndInvalidFormatControls() throws {
        let root = try temporaryDirectory()
        let catalog = root.appendingPathComponent("fixture.xcstrings")
        let file = root.appendingPathComponent("one.swift")
        let empty = root.appendingPathComponent("empty")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: false)
        let key = "进度 %@ %.1f%%"
        func run(_ path: URL, hans: String? = "进度 %@ %.1f%%", en: String = "Progress %@ %.1f%%") throws -> (Int32, String) {
            var values = ["en": en, "zh-Hant": key]
            values["zh-Hans"] = hans
            let units = values.mapValues { ["stringUnit": ["value": $0, "state": "translated"]] }
            let source: [String: Any] = ["sourceLanguage": "zh-Hans", "strings": [key: ["localizations": units]]]
            try JSONSerialization.data(withJSONObject: source).write(to: catalog)
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/swift")
            task.arguments = [repository.appendingPathComponent("Tools/LocalizationAudit.swift").path,
                              catalog.path, path.path, "--strict-source"]
            let output = Pipe()
            task.standardOutput = output
            task.standardError = output
            try task.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            return (task.terminationStatus, String(decoding: data, as: UTF8.self))
        }
        try "let s = \"未登记中文\"".write(to: file, atomically: true, encoding: .utf8)
        let failed = try run(file)
        XCTAssertEqual(failed.0, 3, failed.1)
        XCTAssertTrue(failed.1.contains("source_files_scanned=1"))
        XCTAssertTrue(failed.1.contains("source_static_missing=1"))
        XCTAssertEqual(try run(root).0, 3)
        XCTAssertEqual(try run(empty).0, 1)
        try "let s = \"\(key)\"".write(to: file, atomically: true, encoding: .utf8)
        XCTAssertEqual(try run(file).0, 0)
        XCTAssertEqual(try run(file, hans: nil).0, 1)
        XCTAssertEqual(try run(file, hans: "进度 %@ %.2f%%").0, 1)
        XCTAssertEqual(try run(file, en: "%.1f%% %@").0, 1)
    }
}

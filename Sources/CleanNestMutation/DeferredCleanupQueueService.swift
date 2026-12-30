import AppKit
import CleanNestCore
import Darwin
import Foundation

/// Zero-polling exit-triggered deferred cleanup queue.
/// Watches GUI app termination (`NSWorkspace.didTerminateApplicationNotification`)
/// and non-GUI process exit (`DispatchSource.makeProcessSource(..., eventMask: .exit)`).
/// After a settle delay (default 1.5s), re-verifies `(st_dev, st_ino, mtime)` and `lsof == 0`
/// before moving the item to Trash and recording it into `CleanupExecutionLedger`.
public final class DeferredCleanupQueueService: @unchecked Sendable {
    public typealias OpenFilesProvider = @Sendable () async -> [String]
    public typealias TrashExecutor = @Sendable (URL) async -> TrashOutcome

    public let queueURL: URL
    public let ledgerURL: URL
    public let homeDirectory: URL
    public let settleDelaySeconds: TimeInterval
    private let openFilesProvider: OpenFilesProvider
    private let trashExecutor: TrashExecutor
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.zone.cleannest.deferred-cleanup", qos: .utility)
    private var snapshot: DeferredCleanupQueueSnapshot
    private var processSources: [Int32: DispatchSourceProcess] = [:]
    private var workspaceObserver: NSObjectProtocol?
    private var isStarted = false

    public init(
        queueURL: URL = CleanNestDataPaths.deferredCleanupQueue(),
        ledgerURL: URL = CleanNestDataPaths.cleanupExecutionLedger(),
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        settleDelaySeconds: TimeInterval = 1.5,
        openFilesProvider: OpenFilesProvider? = nil,
        trashExecutor: TrashExecutor? = nil
    ) {
        self.queueURL = queueURL.standardizedFileURL
        self.ledgerURL = ledgerURL.standardizedFileURL
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.settleDelaySeconds = max(0.01, settleDelaySeconds)
        self.openFilesProvider = openFilesProvider ?? {
            await IdleStorageProbe.openPaths() ?? []
        }
        self.trashExecutor = trashExecutor ?? { url in
            let service = TrashService(
                policy: SafePathPolicy(homeDirectory: homeDirectory.standardizedFileURL),
                applicationRecycler: { _ in nil }
            )
            if let outcome = await service.trashCleanupTargets([url]).first {
                return outcome
            }
            return TrashOutcome(source: url, trashedURL: nil, errorDescription: "未能移动目标至废纸篓。")
        }
        self.snapshot = Self.loadFromDisk(at: queueURL.standardizedFileURL) ?? DeferredCleanupQueueSnapshot()
    }

    deinit {
        stop()
    }

    public func allItems() -> [DeferredCleanupQueueItem] {
        lock.lock()
        defer { lock.unlock() }
        return snapshot.items
    }

    public func queuedItems() -> [DeferredCleanupQueueItem] {
        lock.lock()
        defer { lock.unlock() }
        return snapshot.items.filter { $0.status == .queued }
    }

    /// Starts NSWorkspace app-termination observer and sweeps persisted items on restart
    /// without blindly trusting historical PIDs.
    public func start() {
        lock.lock()
        guard !isStarted else {
            lock.unlock()
            return
        }
        isStarted = true
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            guard let self else { return }
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier?.lowercased()
            let pid = app?.processIdentifier
            self.scheduleEvaluation(triggerBundleID: bundleID, triggerPID: pid, trustHistoricalPID: true)
        }
        lock.unlock()

        // On startup, never blindly trust persisted PIDs from a prior session:
        // expire overdue entries and check file identity + live lsof directly.
        Task.detached(priority: .utility) { [weak self] in
            await self?.processEligibleItems(triggerBundleID: nil, triggerPID: nil, ignorePersistedPID: true)
        }
    }

    public func stop() {
        lock.lock()
        let observer = workspaceObserver
        workspaceObserver = nil
        let sources = Array(processSources.values)
        processSources.removeAll()
        isStarted = false
        lock.unlock()

        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        for source in sources {
            source.cancel()
        }
    }

    @discardableResult
    public func enqueue(_ item: DeferredCleanupQueueItem) throws -> DeferredCleanupQueueItem {
        lock.lock()
        snapshot.items.append(item)
        snapshot.updatedAt = Date()
        let toSave = snapshot
        lock.unlock()

        try Self.saveToDisk(toSave, at: queueURL)
        NotificationCenter.default.post(name: .cleanNestDeferredCleanupQueueDidChange, object: nil)

        if let pid = item.blockingPID, pid > 1 {
            attachProcessExitWatch(pid: pid)
        }
        return item
    }

    @discardableResult
    public func cancelItem(id: String, now: Date = Date()) throws -> Bool {
        lock.lock()
        guard let index = snapshot.items.firstIndex(where: { $0.id == id && $0.status == .queued }) else {
            lock.unlock()
            return false
        }
        snapshot.items[index].status = .cancelled
        snapshot.items[index].updatedAt = now
        snapshot.updatedAt = now
        let toSave = snapshot
        lock.unlock()

        try Self.saveToDisk(toSave, at: queueURL)
        NotificationCenter.default.post(name: .cleanNestDeferredCleanupQueueDidChange, object: nil)
        return true
    }

    /// Manually triggers a re-check pass (used by tests or after a known blocker exits).
    public func triggerExitCheck(
        forExitedPID pid: Int32? = nil,
        exitedBundleIdentifier: String? = nil,
        now: Date = Date()
    ) async -> [DeferredCleanupQueueItem] {
        await processEligibleItems(
            triggerBundleID: exitedBundleIdentifier?.lowercased(),
            triggerPID: pid,
            ignorePersistedPID: false,
            now: now
        )
    }

    private func attachProcessExitWatch(pid: Int32) {
        lock.lock()
        if processSources[pid] != nil {
            lock.unlock()
            return
        }
        // Verify process exists before registering kqueue EVFILT_PROC watch.
        if Darwin.kill(pid, 0) != 0 && errno == ESRCH {
            lock.unlock()
            scheduleEvaluation(triggerBundleID: nil, triggerPID: pid, trustHistoricalPID: true)
            return
        }
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: queue)
        source.setEventHandler { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let existing = self.processSources.removeValue(forKey: pid)
            self.lock.unlock()
            existing?.cancel()
            self.scheduleEvaluation(triggerBundleID: nil, triggerPID: pid, trustHistoricalPID: true)
        }
        processSources[pid] = source
        lock.unlock()
        source.resume()
    }

    private func scheduleEvaluation(triggerBundleID: String?, triggerPID: Int32?, trustHistoricalPID: Bool) {
        let delayNanos = UInt64(settleDelaySeconds * 1_000_000_000)
        Task.detached(priority: .utility) { [weak self] in
            try? await Task.sleep(nanoseconds: delayNanos)
            await self?.processEligibleItems(
                triggerBundleID: triggerBundleID,
                triggerPID: triggerPID,
                ignorePersistedPID: !trustHistoricalPID
            )
        }
    }

    @discardableResult
    private func processEligibleItems(
        triggerBundleID: String?,
        triggerPID: Int32?,
        ignorePersistedPID: Bool,
        now: Date = Date()
    ) async -> [DeferredCleanupQueueItem] {
        let candidates = queuedItems()

        guard !candidates.isEmpty else { return [] }
        let openPaths = await openFilesProvider()
        let normalizedOpen = openPaths.map { CleanNestPath.fastNormalized($0) }

        var updatedItems: [DeferredCleanupQueueItem] = []
        var changed = false

        for item in candidates {
            if item.expiresAt <= now {
                var expired = item
                expired.status = .expired
                expired.updatedAt = now
                expired.errorDescription = "延迟清理等待超过 7 天 TTL，已自动作废。"
                updateItem(expired)
                updatedItems.append(expired)
                changed = true
                continue
            }

            if !ignorePersistedPID, triggerBundleID != nil || triggerPID != nil {
                let matchesBundle = triggerBundleID != nil && item.blockingBundleIdentifier?.lowercased() == triggerBundleID
                let matchesPID = triggerPID != nil && item.blockingPID == triggerPID
                // Even if triggered by another process, only skip if its named blocker is still running.
                if !matchesBundle && !matchesPID {
                    if let pid = item.blockingPID, pid > 1, Darwin.kill(pid, 0) == 0 {
                        continue
                    }
                }
            }

            let targetURL = URL(fileURLWithPath: item.path).standardizedFileURL
            // Re-verify exact file identity (st_dev, st_ino, mtime) via lstat.
            guard let liveIdentity = try? CleanupExecutionIdentity.capture(at: targetURL, allowSymbolicLink: false),
                  liveIdentity.deviceID == item.expectedDeviceID,
                  liveIdentity.fileID == item.expectedInode,
                  liveIdentity.modificationSeconds == item.expectedMtimeSeconds,
                  liveIdentity.modificationNanoseconds == item.expectedMtimeNanoseconds else {
                var stale = item
                stale.status = .staleIdentity
                stale.updatedAt = now
                stale.errorDescription = "目标文件在等待期间已变动或消失（st_dev/st_ino/mtime 不一致），按 fail-closed 中止。"
                updateItem(stale)
                updatedItems.append(stale)
                changed = true
                continue
            }

            // Re-verify lsof == 0.
            let normTarget = CleanNestPath.fastNormalized(item.path)
            let stillLocked = normalizedOpen.contains { openPath in
                openPath == normTarget || openPath.hasPrefix(normTarget + "/")
            }
            if stillLocked {
                continue
            }

            // Execute TrashService and record into CleanupExecutionLedger.
            let candidate = CleanupCandidate(
                id: "deferred:\(item.id)",
                name: item.displayName,
                url: targetURL,
                kind: .developer,
                allocatedBytes: item.allocatedBytes,
                modifiedAt: Date(timeIntervalSince1970: TimeInterval(item.expectedMtimeSeconds)),
                isRecommended: true,
                detail: "退出触发延迟清理队列执行（事务 \(item.transactionID)）"
            )
            let trashDir = homeDirectory.appendingPathComponent(".Trash", isDirectory: true).standardizedFileURL
            let initialRecord = CleanupExecutionRecord(
                id: item.transactionID,
                candidates: [candidate],
                freeBytesBefore: nil,
                now: now
            )
            _ = CleanupLedgerTransactions.shared.transact(.begin(initialRecord), at: ledgerURL)
            let outcome = await trashExecutor(targetURL)
            let completedRecord = initialRecord.applying(
                outcomes: [outcome],
                trashDirectory: trashDir,
                freeBytesAfter: nil,
                now: now
            )
            _ = CleanupLedgerTransactions.shared.transact(.update(completedRecord, replacing: initialRecord), at: ledgerURL)

            var finished = item
            finished.updatedAt = now
            finished.ledgerRecordID = completedRecord.id
            if outcome.succeeded {
                finished.status = .completed
                finished.errorDescription = nil
            } else {
                finished.status = .failed
                finished.errorDescription = outcome.errorDescription ?? "移入废纸篓失败。"
            }
            updateItem(finished)
            updatedItems.append(finished)
            changed = true
        }

        if changed {
            let toSave = stampSnapshot(now: now)
            try? Self.saveToDisk(toSave, at: queueURL)
            NotificationCenter.default.post(name: .cleanNestDeferredCleanupQueueDidChange, object: nil)
        }
        return updatedItems
    }

    private func stampSnapshot(now: Date) -> DeferredCleanupQueueSnapshot {
        lock.lock()
        defer { lock.unlock() }
        snapshot.updatedAt = now
        return snapshot
    }

    private func updateItem(_ updated: DeferredCleanupQueueItem) {
        lock.lock()
        defer { lock.unlock() }
        if let index = snapshot.items.firstIndex(where: { $0.id == updated.id }) {
            snapshot.items[index] = updated
        }
    }

    private static func loadFromDisk(at url: URL) -> DeferredCleanupQueueSnapshot? {
        guard let data = ProSecureFileIO.readBoundedRegularFile(at: url, maxBytes: 512 * 1_024) else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode(DeferredCleanupQueueSnapshot.self, from: data),
              decoded.schemaVersion == DeferredCleanupQueueSnapshot.currentSchemaVersion else {
            return nil
        }
        return decoded
    }

    private static func saveToDisk(_ snapshot: DeferredCleanupQueueSnapshot, at url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(snapshot)
        try ProSecureFileIO.atomicWrite0600(data: data, to: url)
    }
}

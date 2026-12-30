import AppKit
import CleanNestCore
import Darwin
import Foundation

/// Thread-safe shared container for dynamically updated authorized workspace roots.
internal final class AuthorizedWorkspaceRootsBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [URL]

    init(_ initial: [URL]) {
        self.storage = initial.map(\.standardizedFileURL)
    }

    var roots: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func replace(with next: [URL]) {
        let normalized = next.map(\.standardizedFileURL)
        lock.lock()
        storage = normalized
        lock.unlock()
    }
}

/// Zero-polling exit-triggered deferred cleanup queue.
/// Watches GUI app termination (`NSWorkspace.didTerminateApplicationNotification`)
/// and non-GUI process exit (`DispatchSource.makeProcessSource(..., eventMask: .exit)`).
/// After a settle delay (default 1.5s), re-verifies `(st_dev, st_ino, mtime)` and `lsof == 0`
/// before moving the item to Trash and recording it into `CleanupExecutionLedger`.
public final class DeferredCleanupQueueService: @unchecked Sendable {
    public typealias OpenFilesProvider = @Sendable () async -> [String]?
    public typealias TrashExecutor = @Sendable (URL) async -> TrashOutcome
    public typealias DomainTrashExecutor = @Sendable (URL, ProAutopilotDomain) async -> TrashOutcome
    public typealias GitStatusProvider = @Sendable (URL) async -> ProjectGitWorktreeStatus
    public typealias RunningContainerEnginesProvider = @Sendable () -> Set<ContainerEngineKind>

    public let queueURL: URL
    public let ledgerURL: URL
    public let homeDirectory: URL
    public var authorizedWorkspaceRoots: [URL] {
        workspaceRootsBox.roots
    }
    public let preferenceStore: ProPreferenceLedgerStore
    public let settleDelaySeconds: TimeInterval
    private let workspaceRootsBox: AuthorizedWorkspaceRootsBox
    private let openFilesProvider: OpenFilesProvider
    private let domainTrashExecutor: DomainTrashExecutor
    private let gitStatusProvider: GitStatusProvider
    private let runningContainerEnginesProvider: RunningContainerEnginesProvider
    private let lock = NSLock()
    private let persistenceLock = NSLock()
    private let queue = DispatchQueue(label: "com.zone.cleannest.deferred-cleanup", qos: .utility)
    private var snapshot: DeferredCleanupQueueSnapshot
    private var inFlightItemIDs: Set<String> = []
    private var inFlightWaiters: [CheckedContinuation<Void, Never>] = []
    private var executingItemIDs: Set<String> = []
    private var processSources: [Int32: DispatchSourceProcess] = [:]
    private var workspaceObserver: NSObjectProtocol?
    private var startupSweepTask: Task<Void, Never>?
    private var isStarted = false

    public init(
        queueURL: URL = CleanNestDataPaths.deferredCleanupQueue(),
        ledgerURL: URL = CleanNestDataPaths.cleanupExecutionLedger(),
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        preferenceStore: ProPreferenceLedgerStore = ProPreferenceLedgerStore(),
        settleDelaySeconds: TimeInterval = 1.5,
        customDarwinUserRoot: URL? = nil,
        authorizedWorkspaceRoots: [URL] = [],
        isolatedTrashDirectory: URL? = nil,
        openFilesProvider: OpenFilesProvider? = nil,
        trashExecutor: TrashExecutor? = nil,
        domainTrashExecutor: DomainTrashExecutor? = nil,
        gitStatusProvider: GitStatusProvider? = nil,
        runningContainerEnginesProvider: RunningContainerEnginesProvider? = nil
    ) {
        let stdHome = homeDirectory.standardizedFileURL
        let rootsBox = AuthorizedWorkspaceRootsBox(authorizedWorkspaceRoots)
        self.queueURL = queueURL.standardizedFileURL
        self.ledgerURL = ledgerURL.standardizedFileURL
        self.homeDirectory = stdHome
        self.workspaceRootsBox = rootsBox
        self.preferenceStore = preferenceStore
        self.settleDelaySeconds = max(0.01, settleDelaySeconds)
        let resolvedOpenFilesProvider: OpenFilesProvider = openFilesProvider ?? {
            await IdleStorageProbe.openPaths()
        }
        self.openFilesProvider = resolvedOpenFilesProvider
        if let domainTrashExecutor {
            self.domainTrashExecutor = domainTrashExecutor
        } else if let trashExecutor {
            self.domainTrashExecutor = { url, _ in
                await trashExecutor(url)
            }
        } else {
            let stdDarwinRoot = customDarwinUserRoot?.standardizedFileURL
            let stdIsolatedTrash = isolatedTrashDirectory?.standardizedFileURL
            self.domainTrashExecutor = { url, domain in
                let service = TrashService(
                    policy: SafePathPolicy(
                        homeDirectory: stdHome,
                        optedInWorkspaceRoots: rootsBox.roots
                    ),
                    applicationRecycler: { _ in nil },
                    cleanupActivityProbe: {
                        guard let openPaths = await resolvedOpenFilesProvider() else {
                            return AgentWorkspaceOpenFileProbe.Result(
                                records: [],
                                succeeded: false,
                                diagnostic: "lsof_probe_unavailable"
                            )
                        }
                        let records = openPaths.map { AgentWorkspaceOpenFile(processID: 0, commandName: "", path: $0) }
                        return AgentWorkspaceOpenFileProbe.Result(records: records, succeeded: true, diagnostic: "")
                    }
                )
                return await service.trashProAutopilotTarget(
                    url,
                    domain: domain,
                    customDarwinUserRoot: stdDarwinRoot,
                    isolatedTrashDirectory: stdIsolatedTrash
                )
            }
        }
        self.gitStatusProvider = gitStatusProvider ?? { repoRoot in
            await ProjectArtifactScanner.defaultReadOnlyGitStatusProbe(repoRoot)
        }
        self.runningContainerEnginesProvider = runningContainerEnginesProvider ?? {
            ContainerSimulatorAuditor.activeRunningEngines()
        }
        self.snapshot = Self.loadFromDisk(at: queueURL.standardizedFileURL) ?? DeferredCleanupQueueSnapshot()
    }

    deinit {
        stop()
    }

    public func updateAuthorizedWorkspaceRoots(_ roots: [URL]) {
        workspaceRootsBox.replace(with: roots)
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
    /// after stripping stale cross-restart `blockingPID` values so PID reuse can never
    /// wedge queued entries.
    public func start() {
        var clearedHistoricalPIDs = false

        lock.lock()
        guard !isStarted else {
            lock.unlock()
            return
        }
        isStarted = true
        for index in snapshot.items.indices where snapshot.items[index].status == .queued {
            if snapshot.items[index].blockingPID != nil {
                snapshot.items[index].blockingPID = nil
                clearedHistoricalPIDs = true
            }
        }
        if clearedHistoricalPIDs {
            snapshot.updatedAt = Date()
        }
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

        if clearedHistoricalPIDs {
            try? persistCurrentSnapshot()
        }

        // On startup, expire overdue entries and check file identity + live lsof directly.
        let sweepTask = Task.detached(priority: .utility) { [weak self] in
            _ = await self?.processEligibleItems(triggerBundleID: nil, triggerPID: nil, ignorePersistedPID: true)
        }
        lock.lock()
        if isStarted {
            startupSweepTask = sweepTask
        } else {
            sweepTask.cancel()
        }
        lock.unlock()
    }

    public func stop() {
        lock.lock()
        let observer = workspaceObserver
        workspaceObserver = nil
        let sweepTask = startupSweepTask
        startupSweepTask = nil
        let sources = Array(processSources.values)
        processSources.removeAll()
        isStarted = false
        lock.unlock()

        sweepTask?.cancel()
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
        lock.unlock()

        try persistCurrentSnapshot()
        NotificationCenter.default.post(name: .cleanNestDeferredCleanupQueueDidChange, object: nil)

        if let pid = item.blockingPID, pid > 1 {
            attachProcessExitWatch(pid: pid)
        }
        return item
    }

    @discardableResult
    public func cancelItem(id: String, now: Date = Date()) throws -> Bool {
        let diskItem = Self.loadFromDisk(at: queueURL)?.items.first(where: { $0.id == id })

        lock.lock()
        guard let index = snapshot.items.firstIndex(where: { $0.id == id }) else {
            lock.unlock()
            return false
        }
        if let diskItem, Self.isImmutableTerminalStatus(diskItem.status) {
            if !Self.isImmutableTerminalStatus(snapshot.items[index].status) {
                snapshot.items[index] = diskItem
            }
            lock.unlock()
            return false
        }
        guard snapshot.items[index].status == .queued, !executingItemIDs.contains(id) else {
            lock.unlock()
            return false
        }
        snapshot.items[index].status = .cancelled
        snapshot.items[index].updatedAt = now
        snapshot.updatedAt = now
        lock.unlock()

        try persistCurrentSnapshot()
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
        var attemptedIDs: Set<String> = []
        var updatedItems: [DeferredCleanupQueueItem] = []

        while true {
            let candidates = claimQueuedItems { !attemptedIDs.contains($0.id) }
            if candidates.isEmpty {
                let pendingInFlight = inFlightQueuedItemIDs(excluding: attemptedIDs)
                if pendingInFlight.isEmpty {
                    break
                }
                await waitForInFlightRelease(of: pendingInFlight)
                continue
            }

            let claimedIDs = Set(candidates.map(\.id))
            attemptedIDs.formUnion(claimedIDs)
            var probeUnavailable = false

            batch: do {
                defer { releaseClaimedItems(claimedIDs) }

                // Fail-closed: if lsof open-file probe is unavailable, keep every entry queued
                // without advancing execution or falsely marking it failed.
                guard let openPaths = await openFilesProvider() else {
                    probeUnavailable = true
                    break batch
                }

                // Re-load effective preference ledger (including EvolutionMemory `preferKeep` signals)
                // on every dequeue pass so shields added while waiting strictly veto execution.
                let effectiveLedger = preferenceStore.loadEffectiveLedger()
                let runningContainerEngines: Set<ContainerEngineKind>? = candidates.contains(where: { $0.domain == .containerVirtualDisk })
                    ? runningContainerEnginesProvider()
                    : nil

                var changed = false

                for item in candidates {
                    if item.expiresAt <= now {
                        var expired = item
                        expired.status = .expired
                        expired.updatedAt = now
                        expired.errorDescription = "延迟清理等待超过 7 天 TTL，已自动作废。"
                        if let committed = updateItem(expired) {
                            updatedItems.append(committed)
                            changed = true
                        }
                        continue
                    }

                    let protectedByPath = effectiveLedger.isPathProtected(item.path)
                    let protectedByModelFamily = item.modelFamilyKey.map { effectiveLedger.isModelFamilyProtected($0) } == true
                    if protectedByPath || protectedByModelFamily {
                        var cancelled = item
                        cancelled.status = .cancelled
                        cancelled.updatedAt = now
                        cancelled.errorDescription = protectedByModelFamily
                            ? "protected_by_preference_ledger: model family is protected by local preference shield."
                            : "protected_by_preference_ledger: target path is protected by local preference shield."
                        if let committed = updateItem(cancelled) {
                            updatedItems.append(committed)
                            changed = true
                        }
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
                        if let committed = updateItem(stale) {
                            updatedItems.append(committed)
                            changed = true
                        }
                        continue
                    }

                    // Re-verify lsof == 0 (normalizing /var <-> /private/var and symlinks).
                    if IdleStorageProbe.containsOpenFile(openPaths, matchingPath: item.path) {
                        continue
                    }

                    // Re-verify live container engine lock before trashing any container virtual disk.
                    if item.domain == .containerVirtualDisk, let activeEngines = runningContainerEngines {
                        let owningEngine = item.containerEngineRawValue.flatMap(ContainerEngineKind.init(rawValue:))
                            ?? ContainerEngineKind.matchingEngine(for: targetURL, homeDirectory: homeDirectory)
                        if let owningEngine {
                            if activeEngines.contains(owningEngine) {
                                continue
                            }
                        } else if !activeEngines.isEmpty {
                            continue
                        }
                    }

                    // Re-verify live Git worktree cleanliness for staleWorktree or project-associated items (fail-closed).
                    if item.domain == .staleWorktree || item.associatedProject != nil {
                        let parentDir = targetURL.deletingLastPathComponent()
                        let boundRoot: URL = {
                            let resolvedParent = parentDir.resolvingSymlinksInPath().standardizedFileURL.path
                            if let matchedWorkspace = authorizedWorkspaceRoots.first(where: {
                                let canon = $0.resolvingSymlinksInPath().standardizedFileURL.path
                                return resolvedParent == canon || resolvedParent.hasPrefix(canon + "/")
                            }) {
                                return matchedWorkspace
                            }
                            return homeDirectory
                        }()
                        let gitInfo = ProjectArtifactScanner.locateGitRepository(
                            for: parentDir,
                            boundedBy: boundRoot
                        )
                        if let repoRoot = gitInfo.repoRoot {
                            let gitStatus = await gitStatusProvider(repoRoot)
                            switch gitStatus {
                            case .clean:
                                break
                            case .dirty:
                                var blocked = item
                                blocked.status = .failed
                                blocked.updatedAt = now
                                blocked.errorDescription = "git_worktree_dirty: repository has uncommitted changes; deferred cleanup aborted fail-closed."
                                if let committed = updateItem(blocked) {
                                    updatedItems.append(committed)
                                    changed = true
                                }
                                continue
                            case .unavailable, .notGitRepository:
                                var blocked = item
                                blocked.status = .failed
                                blocked.updatedAt = now
                                blocked.errorDescription = "git_probe_unavailable: Git status probe unavailable; deferred cleanup aborted fail-closed."
                                if let committed = updateItem(blocked) {
                                    updatedItems.append(committed)
                                    changed = true
                                }
                                continue
                            }
                        } else if item.domain == .staleWorktree {
                            var blocked = item
                            blocked.status = .failed
                            blocked.updatedAt = now
                            blocked.errorDescription = "git_probe_unavailable: unable to locate Git repository root for deferred worktree item."
                            if let committed = updateItem(blocked) {
                                updatedItems.append(committed)
                                changed = true
                            }
                            continue
                        }
                    }

                    // Re-verify under lock that the item is still `.queued` (not cancelled while waiting on probes)
                    // before opening a ledger transaction or invoking `domainTrashExecutor`.
                    guard beginExecutionIfStillQueued(id: item.id) else {
                        continue
                    }
                    do {
                        defer { endExecution(id: item.id) }

                        // Execute domain-routed TrashService and record into CleanupExecutionLedger.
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
                        let existingIDs = Set(
                            CleanupLedgerTransactions.shared.transact(.read, at: ledgerURL).snapshot.records.map(\.id)
                        )
                        let recordID = existingIDs.contains(item.transactionID)
                            ? "\(item.transactionID)_\(item.id)"
                            : item.transactionID
                        let initialRecord = CleanupExecutionRecord(
                            id: recordID,
                            candidates: [candidate],
                            freeBytesBefore: nil,
                            now: now
                        )
                        _ = CleanupLedgerTransactions.shared.transact(.begin(initialRecord), at: ledgerURL)
                        let outcome = await domainTrashExecutor(targetURL, item.domain)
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
                        if let committed = updateItem(finished) {
                            updatedItems.append(committed)
                            changed = true
                        }
                    }
                }

                if changed {
                    stampSnapshot(now: now)
                    try? persistCurrentSnapshot()
                    NotificationCenter.default.post(name: .cleanNestDeferredCleanupQueueDidChange, object: nil)
                }
            }

            if probeUnavailable {
                break
            }
        }

        return updatedItems
    }

    private func claimQueuedItems(
        matching predicate: (DeferredCleanupQueueItem) -> Bool = { _ in true }
    ) -> [DeferredCleanupQueueItem] {
        lock.lock()
        defer { lock.unlock() }
        var claimed: [DeferredCleanupQueueItem] = []
        for item in snapshot.items where item.status == .queued
            && !inFlightItemIDs.contains(item.id)
            && predicate(item)
        {
            inFlightItemIDs.insert(item.id)
            claimed.append(item)
        }
        return claimed
    }

    private func inFlightQueuedItemIDs(excluding excludedIDs: Set<String>) -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return Set(
            snapshot.items.compactMap { item in
                guard item.status == .queued,
                      inFlightItemIDs.contains(item.id),
                      !excludedIDs.contains(item.id) else {
                    return nil
                }
                return item.id
            }
        )
    }

    private func waitForInFlightRelease(of pendingIDs: Set<String>) async {
        await withCheckedContinuation { continuation in
            lock.lock()
            let stillInFlight = snapshot.items.contains { item in
                item.status == .queued
                    && pendingIDs.contains(item.id)
                    && inFlightItemIDs.contains(item.id)
            }
            if stillInFlight {
                inFlightWaiters.append(continuation)
                lock.unlock()
            } else {
                lock.unlock()
                continuation.resume()
            }
        }
    }

    private func releaseClaimedItems(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        lock.lock()
        inFlightItemIDs.subtract(ids)
        let waiters = inFlightWaiters
        inFlightWaiters.removeAll()
        lock.unlock()
        for waiter in waiters {
            waiter.resume()
        }
    }

    private func beginExecutionIfStillQueued(id: String) -> Bool {
        let diskItem = Self.loadFromDisk(at: queueURL)?.items.first(where: { $0.id == id })

        lock.lock()
        defer { lock.unlock() }
        guard let index = snapshot.items.firstIndex(where: { $0.id == id }) else {
            return false
        }
        if let diskItem, Self.isImmutableTerminalStatus(diskItem.status) {
            if !Self.isImmutableTerminalStatus(snapshot.items[index].status) {
                snapshot.items[index] = diskItem
            }
            return false
        }
        guard snapshot.items[index].status == .queued else {
            return false
        }
        executingItemIDs.insert(id)
        return true
    }

    private func endExecution(id: String) {
        lock.lock()
        executingItemIDs.remove(id)
        lock.unlock()
    }

    private func stampSnapshot(now: Date) {
        lock.lock()
        snapshot.updatedAt = now
        lock.unlock()
    }

    private func persistCurrentSnapshot() throws {
        persistenceLock.lock()
        defer { persistenceLock.unlock() }
        lock.lock()
        let current = snapshot
        lock.unlock()
        try Self.saveToDisk(current, at: queueURL)
    }

    private static func isImmutableTerminalStatus(_ status: DeferredCleanupItemStatus) -> Bool {
        switch status {
        case .completed, .cancelled, .expired, .staleIdentity:
            return true
        case .queued, .failed:
            return false
        }
    }

    private static func canTransition(
        from current: DeferredCleanupItemStatus,
        to next: DeferredCleanupItemStatus
    ) -> Bool {
        if isImmutableTerminalStatus(current) {
            return false
        }
        if next == .queued && current != .queued {
            return false
        }
        return true
    }

    @discardableResult
    private func updateItem(_ updated: DeferredCleanupQueueItem) -> DeferredCleanupQueueItem? {
        let diskItem = Self.loadFromDisk(at: queueURL)?.items.first(where: { $0.id == updated.id })

        lock.lock()
        defer { lock.unlock() }
        guard let index = snapshot.items.firstIndex(where: { $0.id == updated.id }) else {
            return nil
        }
        let current = snapshot.items[index]
        if let diskItem, Self.isImmutableTerminalStatus(diskItem.status) {
            if !Self.isImmutableTerminalStatus(current.status) {
                snapshot.items[index] = diskItem
            }
            return nil
        }
        guard Self.canTransition(from: current.status, to: updated.status) else {
            return nil
        }
        snapshot.items[index] = updated
        return updated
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

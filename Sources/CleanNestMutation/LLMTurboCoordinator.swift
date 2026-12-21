import AppKit
import CleanNestCore
import Darwin
import Foundation

// MARK: - Injectable App Lifecycle Drivers

/// Graceful GUI application termination driver.
/// Production implementation calls `NSRunningApplication.terminate()` only —
/// never `SIGSTOP` or `SIGKILL`.
public protocol AppTerminationDriver: Sendable {
    func terminateGracefully(pid: Int32, bundleIdentifier: String) -> Bool
}

public struct WorkspaceAppTerminationDriver: AppTerminationDriver {
    public init() {}

    public func terminateGracefully(pid: Int32, bundleIdentifier: String) -> Bool {
        guard pid > 1, !bundleIdentifier.isEmpty else { return false }
        guard let app = NSRunningApplication(processIdentifier: pid),
              app.bundleIdentifier == bundleIdentifier,
              !app.isActive,
              !app.isTerminated else {
            return false
        }
        return app.terminate()
    }
}

/// Non-blocking GUI application launch driver for unconditional Turbo restore.
public protocol AppLaunchDriver: Sendable {
    func launchApplication(at bundleURL: URL, bundleIdentifier: String) async throws
}

public enum WorkspaceAppLaunchError: LocalizedError, Equatable, Sendable {
    case symlinkRejected(String)
    case bundleNotDirectory(String)
    case bundleIdentifierMismatch(expected: String, actual: String?)

    public var errorDescription: String? {
        switch self {
        case .symlinkRejected(let name):
            return "拒绝启动符号链接应用路径：\(name)"
        case .bundleNotDirectory(let name):
            return "应用包路径不存在或不是常规目录：\(name)"
        case .bundleIdentifierMismatch(let expected, let actual):
            return "应用 Bundle ID 校验不匹配（预期 \(expected)，实际 \(actual ?? "无")），已拒绝恢复启动。"
        }
    }
}

public struct WorkspaceAppLaunchDriver: AppLaunchDriver {
    public init() {}

    /// Verifies via `lstat` that `bundleURL` is a real non-symlink bundle directory
    /// and that its `CFBundleIdentifier` matches `expectedBundleIdentifier`.
    public static func validateBundleForLaunch(
        at bundleURL: URL,
        expectedBundleIdentifier: String
    ) throws {
        let standardized = bundleURL.standardizedFileURL
        var st = stat()
        guard standardized.path.withCString({ Darwin.lstat($0, &st) }) == 0 else {
            throw WorkspaceAppLaunchError.bundleNotDirectory(standardized.lastPathComponent)
        }
        let fileType = st.st_mode & S_IFMT
        if fileType == S_IFLNK {
            throw WorkspaceAppLaunchError.symlinkRejected(standardized.lastPathComponent)
        }
        guard fileType == S_IFDIR else {
            throw WorkspaceAppLaunchError.bundleNotDirectory(standardized.lastPathComponent)
        }
        let actualBundleID = Bundle(url: standardized)?.bundleIdentifier
        guard actualBundleID == expectedBundleIdentifier else {
            throw WorkspaceAppLaunchError.bundleIdentifierMismatch(
                expected: expectedBundleIdentifier,
                actual: actualBundleID
            )
        }
    }

    public func launchApplication(at bundleURL: URL, bundleIdentifier: String) async throws {
        let standardized = bundleURL.standardizedFileURL
        try Self.validateBundleForLaunch(at: standardized, expectedBundleIdentifier: bundleIdentifier)
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.addsToRecentItems = false
        _ = try await NSWorkspace.shared.openApplication(at: standardized, configuration: config)
    }
}

// MARK: - Session Journal & Outcomes

public struct TurboSessionJournalEntry: Codable, Equatable, Hashable, Sendable {
    public let bundleIdentifier: String
    public let displayName: String
    public let bundlePath: String
    public let physicalFootprintBytes: Int64

    public init(
        bundleIdentifier: String,
        displayName: String,
        bundlePath: String,
        physicalFootprintBytes: Int64
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.bundlePath = bundlePath
        self.physicalFootprintBytes = max(0, physicalFootprintBytes)
    }
}

public struct TurboSessionJournal: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let createdAt: Date
    public let terminatedApps: [TurboSessionJournalEntry]

    public init(
        schemaVersion: Int = TurboSessionJournal.currentSchemaVersion,
        createdAt: Date = Date(),
        terminatedApps: [TurboSessionJournalEntry]
    ) {
        self.schemaVersion = schemaVersion
        self.createdAt = createdAt
        self.terminatedApps = terminatedApps
    }
}

public struct LLMTurboActivationResult: Equatable, Sendable {
    public let activatedAt: Date
    public let orphanBatchResult: OrphanProcessReapBatchResult?
    public let terminatedApps: [TurboSessionJournalEntry]
    public let failedToTerminateBundleIDs: [String]
    public let skippedProtectedAppNames: [String]
    public let estimatedReclaimedBytes: Int64
    public let journalWritten: Bool

    public var replayBoundary: SessionReplayBoundary {
        SessionReplayBoundary(
            journalPersisted: journalWritten,
            recordedApplicationBundleIDs: terminatedApps.map(\.bundleIdentifier)
        )
    }

    public init(
        activatedAt: Date,
        orphanBatchResult: OrphanProcessReapBatchResult?,
        terminatedApps: [TurboSessionJournalEntry],
        failedToTerminateBundleIDs: [String],
        skippedProtectedAppNames: [String],
        estimatedReclaimedBytes: Int64,
        journalWritten: Bool
    ) {
        self.activatedAt = activatedAt
        self.orphanBatchResult = orphanBatchResult
        self.terminatedApps = terminatedApps
        self.failedToTerminateBundleIDs = failedToTerminateBundleIDs
        self.skippedProtectedAppNames = skippedProtectedAppNames
        self.estimatedReclaimedBytes = max(0, estimatedReclaimedBytes)
        self.journalWritten = journalWritten
    }
}

public struct LLMTurboRestoreResult: Equatable, Sendable {
    public let restoredBundleIDs: [String]
    public let failedBundleIDs: [String]
    public let hadJournal: Bool
    public let journalCleared: Bool

    public init(
        restoredBundleIDs: [String],
        failedBundleIDs: [String],
        hadJournal: Bool,
        journalCleared: Bool
    ) {
        self.restoredBundleIDs = restoredBundleIDs
        self.failedBundleIDs = failedBundleIDs
        self.hadJournal = hadJournal
        self.journalCleared = journalCleared
    }
}

// MARK: - LLM Turbo Coordinator

/// Orchestrates Pro-gated LLM Turbo activation and unconditional, license-free session restore.
public struct LLMTurboCoordinator: Sendable {
    private let licenseGate: ProLicenseGate
    private let orphanReaper: OrphanProcessReaper
    private let valueLedgerStore: ProValueLedgerStore
    private let journalURL: URL
    private let terminationDriver: AppTerminationDriver
    private let launchDriver: AppLaunchDriver
    private let now: @Sendable () -> Date

    public init(
        licenseGate: ProLicenseGate = ProLicenseGate(),
        orphanReaper: OrphanProcessReaper = OrphanProcessReaper(),
        valueLedgerStore: ProValueLedgerStore = ProValueLedgerStore(),
        journalURL: URL = CleanNestDataPaths.turboSessionJournal(),
        terminationDriver: AppTerminationDriver = WorkspaceAppTerminationDriver(),
        launchDriver: AppLaunchDriver = WorkspaceAppLaunchDriver(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.licenseGate = licenseGate
        self.orphanReaper = orphanReaper
        self.valueLedgerStore = valueLedgerStore
        self.journalURL = journalURL.standardizedFileURL
        self.terminationDriver = terminationDriver
        self.launchDriver = launchDriver
        self.now = now
    }

    /// Reads the currently persisted Turbo restore journal without requiring any license.
    public func currentRestoreJournal() -> TurboSessionJournal? {
        guard let data = ProSecureFileIO.readBoundedRegularFile(at: journalURL) else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let journal = try? decoder.decode(TurboSessionJournal.self, from: data),
              journal.schemaVersion == TurboSessionJournal.currentSchemaVersion else {
            return nil
        }
        return journal
    }

    /// Activates LLM Turbo after verifying an active offline CN1 Pro license:
    /// 1. Refuses frontmost apps, system daemons, CleanNest itself, and active local inference runtimes.
    /// 2. Gently reaps selected orphan processes via `OrphanProcessReaper` (`allowForceKill: false`).
    /// 3. Atomically writes the selected background GUI apps into a `0600` `O_NOFOLLOW` journal
    ///    BEFORE requesting graceful termination via `AppTerminationDriver`.
    /// 4. Records cumulative gains in `ProValueLedgerStore`.
    public func activateTurbo(
        orphanNodes: [AgentProcessNode] = [],
        backgroundApps: [LLMTurboBackgroundAppCandidate] = [],
        activeModels: [ActiveLocalModelDescriptor] = []
    ) throws -> LLMTurboActivationResult {
        try licenseGate.requireProLicense()
        let timestamp = now()

        // Filter out protected apps before touching anything.
        var eligibleApps: [LLMTurboBackgroundAppCandidate] = []
        var skippedNames: [String] = []
        var seenBundleIDs = Set<String>()

        for app in backgroundApps {
            if LLMTurboPlanner.isProtectedBackgroundApp(app, activeModels: activeModels) {
                skippedNames.append(app.displayName.isEmpty ? app.bundleIdentifier : app.displayName)
                continue
            }
            if seenBundleIDs.insert(app.bundleIdentifier).inserted {
                eligibleApps.append(app)
            }
        }

        // 1. Gently reap eligible orphan headless processes (never force-kill in Turbo).
        let eligibleOrphans = orphanNodes.filter {
            $0.disposition == .orphanedCandidate && $0.role != .agentHost && $0.pid > 1
        }
        let orphanResult: OrphanProcessReapBatchResult?
        if eligibleOrphans.isEmpty {
            orphanResult = nil
        } else {
            orphanResult = orphanReaper.reap(nodes: eligibleOrphans, allowForceKill: false, now: now)
        }

        // 2. Merge any existing un-restored journal entries so repeated Turbo runs never lose apps.
        let existingEntries = currentRestoreJournal()?.terminatedApps ?? []
        let plannedEntries = eligibleApps.map {
            TurboSessionJournalEntry(
                bundleIdentifier: $0.bundleIdentifier,
                displayName: $0.displayName,
                bundlePath: $0.bundleURL.path,
                physicalFootprintBytes: $0.physicalFootprintBytes
            )
        }

        // Persist planned journal atomically BEFORE terminating any app (crash-safe recovery).
        if !plannedEntries.isEmpty {
            let preJournal = TurboSessionJournal(
                createdAt: timestamp,
                terminatedApps: Self.mergedEntries(existing: existingEntries, adding: plannedEntries)
            )
            try writeJournal(preJournal)
        }

        // 3. Request graceful termination for each eligible idle background GUI app.
        var terminated: [TurboSessionJournalEntry] = []
        var failedBundleIDs: [String] = []

        for app in eligibleApps {
            if terminationDriver.terminateGracefully(pid: app.pid, bundleIdentifier: app.bundleIdentifier) {
                terminated.append(
                    TurboSessionJournalEntry(
                        bundleIdentifier: app.bundleIdentifier,
                        displayName: app.displayName,
                        bundlePath: app.bundleURL.path,
                        physicalFootprintBytes: app.physicalFootprintBytes
                    )
                )
            } else {
                failedBundleIDs.append(app.bundleIdentifier)
            }
        }

        // 4. Finalize journal to reflect actually terminated apps (plus previously pending entries).
        let finalJournalEntries = Self.mergedEntries(existing: existingEntries, adding: terminated)
        let journalWritten: Bool
        if finalJournalEntries.isEmpty {
            ProSecureFileIO.unlinkRegularFileIfPresent(at: journalURL)
            journalWritten = false
        } else {
            try writeJournal(TurboSessionJournal(createdAt: timestamp, terminatedApps: finalJournalEntries))
            journalWritten = true
        }

        let reclaimedOrphanBytes = orphanResult?.reclaimedFootprintBytes ?? 0
        let reclaimedAppBytes = terminated.reduce(Int64(0)) { $0 + $1.physicalFootprintBytes }
        let totalReclaimed = reclaimedOrphanBytes + reclaimedAppBytes
        let reapedCount = orphanResult?.terminatedCount ?? 0

        if totalReclaimed > 0 || reapedCount > 0 || !terminated.isEmpty {
            _ = try? valueLedgerStore.recordTurboSession(
                reclaimedBytes: totalReclaimed,
                reapedOrphans: reapedCount,
                now: timestamp
            )
        }

        return LLMTurboActivationResult(
            activatedAt: timestamp,
            orphanBatchResult: orphanResult,
            terminatedApps: terminated,
            failedToTerminateBundleIDs: failedBundleIDs,
            skippedProtectedAppNames: skippedNames,
            estimatedReclaimedBytes: totalReclaimed,
            journalWritten: journalWritten
        )
    }

    /// Unconditionally restores applications recorded in the last Turbo session journal.
    ///
    /// SAFETY INVARIANT: This method NEVER checks CN1 license status. Even if the local
    /// license credential has been removed or corrupted, restoring the user's apps always works.
    public func restoreLastTurboSession() async throws -> LLMTurboRestoreResult {
        guard let journal = currentRestoreJournal() else {
            return LLMTurboRestoreResult(
                restoredBundleIDs: [],
                failedBundleIDs: [],
                hadJournal: false,
                journalCleared: true
            )
        }

        var restored: [String] = []
        var remaining: [TurboSessionJournalEntry] = []

        for entry in journal.terminatedApps {
            let url = URL(fileURLWithPath: entry.bundlePath).standardizedFileURL
            do {
                try await launchDriver.launchApplication(at: url, bundleIdentifier: entry.bundleIdentifier)
                restored.append(entry.bundleIdentifier)
            } catch {
                remaining.append(entry)
            }
        }

        let journalCleared: Bool
        if remaining.isEmpty {
            ProSecureFileIO.unlinkRegularFileIfPresent(at: journalURL)
            journalCleared = true
        } else {
            try writeJournal(TurboSessionJournal(createdAt: journal.createdAt, terminatedApps: remaining))
            journalCleared = false
        }

        return LLMTurboRestoreResult(
            restoredBundleIDs: restored,
            failedBundleIDs: remaining.map(\.bundleIdentifier),
            hadJournal: true,
            journalCleared: journalCleared
        )
    }

    // MARK: - Private

    private func writeJournal(_ journal: TurboSessionJournal) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(journal)
        try ProSecureFileIO.atomicWrite0600(data: data, to: journalURL)
    }

    private static func mergedEntries(
        existing: [TurboSessionJournalEntry],
        adding: [TurboSessionJournalEntry]
    ) -> [TurboSessionJournalEntry] {
        var result: [TurboSessionJournalEntry] = []
        var seen = Set<String>()
        for item in existing + adding {
            if seen.insert(item.bundleIdentifier).inserted {
                result.append(item)
            }
        }
        return result
    }
}

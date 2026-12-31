import Foundation

/// Canonical locations for CleanNest-owned local state.
///
/// Keeping these paths in CleanNestCore lets the GUI and the read-only MCP
/// process agree on the same files without environment variables or a network
/// service. Callers may still inject temporary paths in tests.
public enum CleanNestDataPaths {
    public static func applicationSupportDirectory(
        fileManager: FileManager = .default
    ) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("CleanNest", isDirectory: true)
    }

    public static func metricsDatabase(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("metrics.sqlite3", isDirectory: false)
    }

    public static func systemAlertTimeline(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("system-alert-timeline.json", isDirectory: false)
    }

    public static func maintenanceHistory(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("maintenance-history.json", isDirectory: false)
    }

    public static func diskEvidenceSnapshot(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("disk-evidence.json", isDirectory: false)
    }

    public static func diskEvidenceHistory(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("disk-evidence-history.json", isDirectory: false)
    }

    public static func diskScanCache(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("disk-scan-cache.json", isDirectory: false)
    }

    public static func diskManualDecisions(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("disk-manual-decisions.json", isDirectory: false)
    }

    public static func cleanupPreviewSnapshot(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("cleanup-preview.json", isDirectory: false)
    }

    public static func cleanupExecutionLedger(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("cleanup-execution-ledger.json", isDirectory: false)
    }

    public static func activityLog(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("activity.json", isDirectory: false)
    }

    public static func activityLifetimeTotals(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("activity-lifetime-totals.json", isDirectory: false)
    }

    public static func evolutionMemory(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("evolution-memory.json", isDirectory: false)
    }

    public static func agentWorkspaceObservation(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("agent-workspace-observation.json", isDirectory: false)
    }

    public static func agentWorkspaceSummary(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("agent-workspace-summary.json", isDirectory: false)
    }

    public static func agentWorkspaceRecoveryDirectory(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("AgentRecovery", isDirectory: true)
    }

    public static func localModelLedgerSnapshot(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("local-model-ledger.json", isDirectory: false)
    }

    public static func systemDataSnapshot(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("system-data-snapshot.json", isDirectory: false)
    }

    public static func incidentSnapshots(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("incident-snapshots.json", isDirectory: false)
    }

    public static func widgetSnapshot(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("widget-snapshot.json", isDirectory: false)
    }

    public static func proValueLedger(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("pro-value-ledger.json", isDirectory: false)
    }

    public static func turboSessionJournal(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("turbo-session-journal.json", isDirectory: false)
    }

    public static func autopilotIPCDirectory(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("ipc", isDirectory: true)
    }

    public static func autopilotIPCSocket(fileManager: FileManager = .default) -> URL {
        autopilotIPCDirectory(fileManager: fileManager)
            .appendingPathComponent("autopilot.sock", isDirectory: false)
    }

    public static func deferredCleanupQueue(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("deferred-cleanup-queue.json", isDirectory: false)
    }

    public static func proPreferenceLedger(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("pro-preference-ledger.json", isDirectory: false)
    }

    public static func pendingAgentOptimizationPlans(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("pending-agent-plans.json", isDirectory: false)
    }

    public static func modelCoWDedupLedger(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("model-cow-dedup-ledger.json", isDirectory: false)
    }

    public static func proTeamPolicyConfig(fileManager: FileManager = .default) -> URL {
        applicationSupportDirectory(fileManager: fileManager)
            .appendingPathComponent("pro-team-policy.json", isDirectory: false)
    }
}

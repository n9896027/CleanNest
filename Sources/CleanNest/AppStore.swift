import AppKit
import Combine
import Darwin
import Foundation
import ServiceManagement
import CleanNestCore
import CleanNestMutation
import CleanNestThermalContract


extension Notification.Name {
    static let cleanNestSystemUIReloaded = Notification.Name("CleanNestSystemUIReloaded")
}

@MainActor
final class AppStore: ObservableObject {
    static let startupDiskRoot = URL(fileURLWithPath: "/", isDirectory: true).standardizedFileURL

    @Published var selection: SidebarItem? = .overview
    @Published var cleanupSpaceMode: CleanupSpaceSegment = .allItems
    @Published var processesAndPortsMode: ProcessesAndPortsSegment = .backgroundProcesses
    @Published var healthAndRepairMode: HealthAndRepairSegment = .healthCheck
    @Published var developerToolsMode: DeveloperToolsSegment = .containers
    @Published var selectedPortRadarEntryID: String?
    @Published var dismissedOverviewUrgentEventID: String?
    @Published var phase: OperationPhase = .idle { didSet { samplingDemandChanged() } }

    var builtInEngineDisplayName: String { "CleanNest Native" }
    var builtInEngineStatusText: String { CNL10n.string("内置引擎就绪") }
    var builtInEngineDetailText: String { CNL10n.string("无需额外安装") }
    @Published var systemSnapshot: SystemSnapshot?
    @Published var memoryAnalysis: MemoryAnalysis?
    @Published var memoryProcesses: [MemoryProcessSnapshot] = [] {
        didSet {
            let memorySorted = MemoryApplicationGrouper.groups(memoryProcesses, sortedBy: .memory)
            let cpuSorted = MemoryApplicationGrouper.groups(memoryProcesses, sortedBy: .cpu)
            memoryApplicationGroups = memorySorted
            topMemoryApplicationGroups = Array(memorySorted.prefix(5))
            let withCPU = cpuSorted.filter { $0.cpuPercent != nil }
            topCPUApplicationGroups = Array(withCPU.prefix(5))
        }
    }
    var memoryApplicationGroups: [MemoryApplicationGroup] = []
    @Published var topCPUApplicationGroups: [MemoryApplicationGroup] = []
    @Published var topMemoryApplicationGroups: [MemoryApplicationGroup] = []
    @Published var requestedSystemStatusSection: String?
    @Published var requestedIncidentEventID: UUID?
    @Published var localAIDraftEndpoint: String?
    @Published var localAIDraftServiceModelID: String?
    @Published var localAIDraftModelPath: String?
    @Published var localAIDraftExecutablePath: String?
    @Published var requestedProcessSortMode: ProcessSortMode?
    @Published var requestedHighlightedProcessGroupID: String?
    @Published var terminatingMemoryProcessID: String?
    @Published var forceTerminationProcessID: String?
    @Published var memoryProcessMessage: String?
    @Published var memoryProcessMessageIsWarning = false
    @Published var batteryProbeResult = BatteryProbeResult(
        availability: .unreadable,
        level: nil,
        status: "等待检测",
        detail: "尚未读取系统电源接口。"
    )
    @Published var diskTotalBytes: Int64 = 0
    @Published var diskFreeBytes: Int64 = 0
    @Published var metricHistory: [MetricSample] = []
    @Published var metricHistoryRange: MetricHistoryRange = .hour
    @Published var metricsDiagnostic = "正在准备本机历史记录…"
    @Published var metricsRetentionDays = 30
    @Published var metricsSamplingIsActive = false
    @Published var menuBarConfiguration = MenuBarMonitorConfiguration.defaults
    let nativeMonitorSamplePublisher = CurrentValueSubject<NativeMonitorSample?, Never>(nil)
    var nativeMonitorSample: NativeMonitorSample? {
        didSet { nativeMonitorSamplePublisher.send(nativeMonitorSample) }
    }
    var nativeMonitorHistory: [NativeMonitorSample] = []
    @Published var thermalSeriesWindow: ThermalSeriesWindow = .tenMinutes
    @Published var thermalSeriesSlice: ThermalSeriesSlice = .empty
    @Published var focusThermalPowerPanel = false
    @Published var snapshotHostsMenuBarPopover = false
    var demoThermalBuffer: ThermalTimeSeriesBuffer?
    @Published var nativeMonitorIsActive = false
    @Published var nativeMonitorDiagnostic = "正在准备菜单栏实时监测…"
    @Published var systemAlertEvents: [SystemAlertEvent] = []
    @Published var menuBarVisibilityDiagnostic = "正在确认菜单栏显示状态…"
    @Published var globalHotKeyDiagnostic = "正在注册 ⌘⌥M…"
    @Published var launchAtLoginEnabled = false
    @Published var launchAtLoginRequiresApproval = false
    @Published var launchAtLoginDiagnostic = "正在读取登录启动状态…"

    @Published var cleanupCandidates: [CleanupCandidate] = []
    @Published var cleanupProtectedHotArtifacts: [ProjectArtifactHotNotice] = []
    @Published var cleanupFilterColdCachesOnly = false
    @Published var cleanupPreflightSkippedMessage: String?
    @Published var selectedCleanupIDs = Set<String>()
    @Published var includeApplicationCaches = false
    @Published var includeMediaAndDuplicates = true
    var workspaceValidationTask: Task<Void, Never>?
    var workspaceRootRevision: UInt64 = 0
    @Published var optedInWorkspaceRoots: [URL] = [] {
        didSet { workspaceRootRevision &+= 1 }
    }
    @Published var projectArtifactMinimumInactiveDays = ProjectArtifactScanConfiguration.defaultMinimumInactiveDays
    @Published var cleanupScanInsights = CleanupScanInsights.empty
    var cleanupScanRequest: String?
    var cleanupSkippedCount = 0
    @Published var cleanupStage: CleanupStage?
    @Published var restoreReceipt: RestoreReceipt?
    @Published var cleanupScanSession: CleanupScanSession?
    @Published var cleanupScanIncludedMediaAndDuplicates = false
    @Published var cleanupScanIncludedApplicationCaches = false
    @Published var cleanupScanWorkspaceRoots: [URL] = []
    @Published var cleanupScanProjectArtifactInactiveDays = ProjectArtifactScanConfiguration.defaultMinimumInactiveDays
    @Published var workspaceRootFeedbackMessage: String?
    @Published var workspaceRootFeedbackIsWarning = false
    @Published var developerMode = true
    @Published var cleanupHasScanned = false
    @Published var cleanupScanCompletedAt: Date?
    @Published var cleanupScanIsActive = false
    @Published var cleanupReviewItems: [CleanupReviewItem] = []
    @Published var cleanupReviewRetryingID: String?
    @Published var cleanupExecutionLedger = CleanupExecutionLedgerSnapshot()
    @Published var cleanupExecutionLedgerDiagnostic: String?
    @Published var cleanupRestoringItemID: String?
    @Published var cleanupRestoringRecordID: String?
    @Published var requestedCleanupLedgerRecordID: String?
    let ledgerWorker = CleanupLedgerWorker()
    var ledgerGeneration: UInt64 = 0
    var ledgerWriteInFlight = false
    var diskGeneration: UInt64 = 0
    var historyLoadID: UUID?
    var historyLoadTask: Task<Void, Never>?
    var startupEntries: [ActivityEntry] = []
    var clearedStartupActivities = false
    var resetStartupTotals = false
    var clearedStartupAlerts = false
    var recoveryLoadID = UUID()
    var policyImportID = UUID()
    let receiptWrites = DispatchQueue(label: "CleanNest.receiptWrites", qos: .utility)
    var ledgerPresence: [String: LedgerPresence] = [:]
    @Published var cleanupLedgerRefreshToken = UUID()
    @Published var mountedInstallerVolumes: [MountedInstallerVolume] = []
    @Published var ejectingMountedInstallerID: String?
    @Published var mountedInstallerMessage: String?
    @Published var mountedInstallerMessageIsWarning = false
    @Published var localAIEnabled = true
    @Published var localAIEndpoint = "http://127.0.0.1:8080/v1"
    @Published var localAIServiceModelID = ""
    @Published var localAIModelPath = ""
    @Published var localAIExecutablePath = ""
    @Published var localAIAvailableModels: [LocalModelDescriptor] = []
    @Published var localAIAvailableServiceModelIDs: [String] = []
    @Published var localAIDefaultServiceModelID: String?
    @Published var localAIModelCatalogIsRefreshing = false
    @Published var localAIModelCatalogDiagnostic = "尚未扫描本机模型"
    @Published var localAIServiceState: LocalAIServiceState = .unchecked
    @Published var localAIProcessOwned = false
    @Published var cleanupAIPhase: CleanupAIPhase = .idle
    @Published var cleanupAIAnalysis: CleanupAIAnalysis? {
        didSet {
            cleanupAIAdviceByCandidateID = Dictionary(
                (cleanupAIAnalysis?.advice ?? []).map { ($0.candidateID, $0) },
                uniquingKeysWith: { _, latest in latest }
            )
        }
    }
    var cleanupAIAdviceByCandidateID: [String: CleanupAIAdvice] = [:]
    @Published var cleanupAIFeedback: Bool?
    @Published var localAIDiagnostic = "尚未检测"
    @Published var localAIConfigurationError: String?
    @Published var localAIProbeLatencyMilliseconds: Double?
    @Published var localAIBenchmarkPhase: LocalAIBenchmarkPhase = .idle
    @Published var localAIBenchmarkResult: LocalAIBenchmarkResult?
    @Published var localModelRuntimeSnapshot = LocalModelRuntimeSnapshot.empty {
        didSet {
            guard localModelRuntimeSnapshot != oldValue else { return }
            if localModelRuntimeSnapshot.capturedAt != oldValue.capturedAt { topologyGeneration &+= 1 }
            scheduleActiveLocalModelDescriptorsRefresh()
        }
    }
    @Published var cachedActiveLocalModelDescriptors: [ActiveLocalModelDescriptor] = []
    @Published var localModelDiscoveryPhase: LocalModelRuntimePhase = .unknown
    @Published var localModelDiscoveryIsRunning = false
    @Published var localModelRuntimeDiagnostic = "尚未检查本地模型运行时"
    @Published var localModelRuntimeTransitions: [LocalModelRuntimeTransition] = []
    @Published var localModelLastWakeCheckAt: Date?
    @Published var localModelMenuBarEnabled = true
    @Published var stoppingExternalLocalModelRuntimeID: String?
    @Published var externalLocalModelStopMessage: String?
    @Published var externalLocalModelStopMessageIsWarning = false
    @Published var externalLocalModelForceCandidateID: String?
    @Published var localModelStorageLedger = LocalModelStorageLedgerSnapshot.empty
    @Published var localModelStorageLedgerIsRefreshing = false
    @Published var localModelStorageActionID: String?
    @Published var localModelStorageMessage: String?
    @Published var localModelStorageMessageIsWarning = false
    @Published var pendingHuggingFaceRemovalPreview: HuggingFaceCacheRemovalPreview?
    @Published var pendingHuggingFaceRemovalEntry: LocalModelStorageEntry?
    @Published var isPreviewingHuggingFaceRemoval = false
    let localModelStorageInspector = LocalModelStorageInspector()

    @Published var applications: [InstalledApplication] = []
    @Published var applicationSearch = ""
    @Published var applicationSortOrder: ApplicationSortOrder = .name
    @Published var selectedApplication: InstalledApplication?
    @Published var selectedApplicationLeftovers: [CleanupCandidate] = []
    @Published var selectedApplicationDependencyIDs: Set<String> = []
    @Published var selectedApplicationDependencyGraph: ApplicationDependencyGraph?
    @Published var applicationDependencyGraphIsLoading = false
    @Published var applicationUninstallSession: ApplicationUninstallSession?
    @Published var applicationsHaveScanned = false
    @Published var applicationDropMessage: String?
    @Published var applicationDropMessageIsWarning = false
    @Published var orphanedLeftovers: [OrphanedLeftoverItem] = []
    @Published var standaloneOrphanedPreferences: [OrphanedLeftoverItem] = []
    @Published var selectedOrphanedLeftoverIDs = Set<String>()
    @Published var orphanedLeftoversHaveScanned = false
    @Published var orphanedLeftoversIsScanning = false { didSet { samplingDemandChanged() } }
    @Published var orphanedLeftoversMessage: String?
    @Published var orphanedLeftoversMessageIsWarning = false
    @Published var lastOrphanedCleanupExecutionID: String?

    @Published var diskReport: DiskReport?
    let systemDataState = SystemDataPresentationState()
    @Published var diskRoot = AppStore.startupDiskRoot {
        didSet { if diskRoot != oldValue { refreshDiskPresentation() } }
    }
    @Published var diskPresentation: DiskPresentation?
    var diskPresentationID = UUID()
    var advisorRevision = UUID()
    @Published var diskHasScanned = false
    @Published var diskScanProgress: DiskScanProgress?
    @Published var diskPartialReport: DiskReport?
    @Published var diskScanCacheHitCount = 0
    @Published var diskScanScannedCount = 0
    @Published var diskScanElapsedSeconds: Double?
    @Published var diskScanCompletedAt: Date?
    @Published var diskVolumeSnapshot: DiskVolumeSnapshot?
    @Published var diskAPFSDiagnosticReport: APFSDiagnosticReport?
    @Published var diskAPFSDiagnosticsAreRefreshing = false
    var diskAPFSDiagnosticsRequestID = UUID()
    @Published var diskScanCoverage: DiskScanCoverage?
    @Published var diskEvidenceProgress: DiskEvidenceProgress?
    @Published var diskEvidenceReport: DiskEvidenceReport? {
        didSet {
            diskEvidenceByID = Dictionary(
                (diskEvidenceReport?.entries ?? []).map { ($0.id, $0) },
                uniquingKeysWith: { _, latest in latest }
            )
        }
    }
    var diskEvidenceByID: [String: DiskEvidenceEntry] = [:]
    @Published var diskPreviousEvidenceReport: DiskEvidenceReport?
    @Published var diskPreviousClassifiedBytes: Int64?
    @Published var diskManualDecisions = DiskManualDecisionStore()
    @Published var diskAIPhase: DiskAIPhase = .idle
    @Published var diskAIAnalysis: DiskAIAnalysis? {
        didSet {
            diskAIAdviceByEntryID = Dictionary(
                (diskAIAnalysis?.advice ?? []).map { ($0.entryID, $0) },
                uniquingKeysWith: { _, latest in latest }
            )
        }
    }
    var diskAIAdviceByEntryID: [String: DiskAIAdvice] = [:]
    @Published var diskAIFeedback: Bool?
    @Published var diskAIChildContexts: [String: DiskAIChildContext] = [:]
    @Published var fullDiskAccessProbeResult: FullDiskAccessProbeResult = .indeterminate
    @Published var fullDiskAccessProbeIsRunning = false
    @Published var fullDiskAccessProbeCompletedAt: Date?
    @Published var waitingForFullDiskAccessReturn = false
    @Published var diskPrivacyBlockMessage: String?
    @Published var hiddenSpaceTrapSnapshot: HiddenSpaceTrapSnapshot?
    var worktreeArtifacts: [WorktreeArtifact] = []
    var toolchainRevisions: [ToolchainRevision] = []
    var storageScanCompleted = false
    @Published var worktreeReviewExpanded = false
    @Published var spaceAdvisorReport: SpaceSavingAdvisorReport?
    @Published var spaceAdvisorIsRunning = false
    @Published var spaceAdvisorStageText: String = ""
    @Published var spaceAdvisorCompletedSteps: Int = 0
    let spaceAdvisorTotalSteps: Int = 7
    var activeSpaceAdvisorTask: Task<Void, Never>? { didSet { samplingDemandChanged() } }
    @Published var spaceAdvisorPendingConfirmation: SpaceAdvisorPendingConfirmation?
    @Published var spaceAdvisorIsExecutingAction = false
    @Published var spaceAdvisorExecutionStageText: String = ""
    @Published var spaceAdvisorFeedbackMessage: String?
    @Published var spaceAdvisorFeedbackIsWarning = false

    @Published var activities: [ActivityEntry] = []
    @Published var activityLifetimeTotals = ActivityLifetimeTotals()
    @Published var maintenanceEvidence: [MaintenanceAction: MaintenanceEvidence] = [:]
    @Published var maintenanceHistory: [MaintenanceRunRecord] = []
    @Published var maintenanceStage: MaintenanceCenterStage = .idle
    @Published var requestedActivityDetailID: UUID?
    @Published var requestedLocalModelSearchQuery: String?
    @Published var requestedShowSystemDataSheet = false
    @Published var diskShowsSystemData = (ProcessInfo.processInfo.environment["CLEANNEST_SNAPSHOT_SYSTEM_DATA"] == "1")
    @Published var requestedSystemDataQuery: String?
    @Published var selectedSettingsSection: CleanNestSettingsSection = .general
    @Published var cliSymlinkState: CLISymlinkState = .notLinked(
        recommendedPath: "~/.local/bin/cleannest",
        inPATH: false,
        homebrewBinaryPath: nil
    )
    @Published var mcpClientStatuses: [MCPClientStatusSummary] = []
    @Published var pendingMCPConfigPreview: MCPConfigChangePreview?
    @Published var cliMCPIntegrationMessage: String?
    @Published var cliMCPIntegrationIsWarning = false
    @Published var evolutionMemory = EvolutionMemory()
    @Published var adeInsightPhase: ADEInsightPhase = .idle
    var adeInsightScanID: UUID?
    @Published var adeContextTaxReport: ADEContextTaxReport?
    @Published var automationPrecheckReport: AutomationPrecheckReport?
    @Published var ciWorkflowAuditReport: CIWorkflowAuditReport?
    @Published var adeInsightCancelNotice: String?
    @Published var requestedSnapshotScrollTarget: String?
    @Published var snapshotFocusedCleanupKind: CleanupKind?
    var activeADEInsightTask: Task<Void, Never>? { didSet { samplingDemandChanged() } }
    let agentWorkspaceState = AgentWorkspacePresentationState()

    var agentWorkspaceSummary: AgentWorkspaceSummary? {
        get { agentWorkspaceState.cachedSummary }
        set { agentWorkspaceState.cachedSummary = newValue }
    }
    var agentWorkspaceSnapshot: AgentWorkspaceSnapshot? {
        get { agentWorkspaceState.snapshot }
        set { agentWorkspaceState.snapshot = newValue }
    }
    var agentWorkspacePhase: AgentWorkspaceScanPhase {
        get { agentWorkspaceState.phase }
        set { agentWorkspaceState.phase = newValue; samplingDemandChanged() }
    }
    var agentWorkspaceDiagnostic: String {
        get { agentWorkspaceState.diagnostic }
        set { agentWorkspaceState.diagnostic = newValue }
    }
    var selectedAgentWorkspaceCandidateIDs: Set<String> {
        get { agentWorkspaceState.selectedCandidateIDs }
        set { agentWorkspaceState.selectedCandidateIDs = newValue }
    }
    var selectedAgentWorkspaceProvider: AgentWorkspaceProvider? {
        get { agentWorkspaceState.selectedProvider }
        set { agentWorkspaceState.selectedProvider = newValue }
    }
    var agentWorkspaceDetailScanningProvider: AgentWorkspaceProvider? {
        get { agentWorkspaceState.detailScanningProvider }
        set { agentWorkspaceState.detailScanningProvider = newValue }
    }
    var agentWorkspaceRecoveryRecords: [AgentWorkspaceRecoveryRecord] {
        get { agentWorkspaceState.recoveryRecords }
        set { agentWorkspaceState.recoveryRecords = newValue }
    }
    var agentWorkspaceRecoveryPhase: AgentWorkspaceRecoveryPhase {
        get { agentWorkspaceState.recoveryPhase }
        set { agentWorkspaceState.recoveryPhase = newValue }
    }
    var agentWorkspaceRecoveryMessage: String? {
        get { agentWorkspaceState.recoveryMessage }
        set { agentWorkspaceState.recoveryMessage = newValue }
    }
    var agentWorkspaceRecoveryMessageIsWarning: Bool {
        get { agentWorkspaceState.recoveryMessageIsWarning }
        set { agentWorkspaceState.recoveryMessageIsWarning = newValue }
    }
    var agentRuleCatalog: AgentRuleCatalog {
        get { agentWorkspaceState.ruleCatalog }
        set { agentWorkspaceState.ruleCatalog = newValue }
    }
    var agentRuleCatalogSource: AgentRuleCatalogSource {
        get { agentWorkspaceState.ruleCatalogSource }
        set { agentWorkspaceState.ruleCatalogSource = newValue }
    }
    var agentRuleCatalogDiagnostic: String {
        get { agentWorkspaceState.ruleCatalogDiagnostic }
        set { agentWorkspaceState.ruleCatalogDiagnostic = newValue }
    }
    var agentDesktopInstallations: [AgentDesktopInstallation] {
        agentWorkspaceState.desktopInstallations
    }
    var agentDesktopCandidates: [AgentDesktopCandidate] {
        agentWorkspaceState.desktopCandidates
    }
    var agentRelatedSoftware: [AgentRelatedSoftwareInstallation] {
        agentWorkspaceState.relatedSoftware
    }
    var agentDesktopInventoryIsEmpty: Bool {
        agentWorkspaceState.desktopInstallations.isEmpty
            && agentWorkspaceState.desktopCandidates.isEmpty
            && agentWorkspaceState.relatedSoftware.isEmpty
    }
    var agentDesktopInventoryIsRefreshing: Bool {
        agentWorkspaceState.desktopInventoryIsRefreshing
    }
    var agentDependencyGraph: AgentDependencyGraphSnapshot {
        get { agentWorkspaceState.dependencyGraph }
        set { agentWorkspaceState.dependencyGraph = newValue }
    }
    var agentDependencyGraphIsRefreshing: Bool {
        get { agentWorkspaceState.dependencyGraphIsRefreshing }
        set { agentWorkspaceState.dependencyGraphIsRefreshing = newValue }
    }
    var nativeDeveloperStorageSnapshot: NativeDeveloperStorageSnapshot? {
        get { agentWorkspaceState.nativeDeveloperStorageSnapshot }
        set { agentWorkspaceState.nativeDeveloperStorageSnapshot = newValue }
    }
    var nativeDeveloperStorageIsRefreshing: Bool {
        get { agentWorkspaceState.nativeDeveloperStorageIsRefreshing }
        set { agentWorkspaceState.nativeDeveloperStorageIsRefreshing = newValue }
    }
    var nativeDeveloperStorageActionTool: NativeDeveloperStorageTool? {
        get { agentWorkspaceState.nativeDeveloperStorageActionTool }
        set { agentWorkspaceState.nativeDeveloperStorageActionTool = newValue }
    }
    var nativeDeveloperStorageMessage: String? {
        get { agentWorkspaceState.nativeDeveloperStorageMessage }
        set { agentWorkspaceState.nativeDeveloperStorageMessage = newValue }
    }
    var nativeDeveloperStorageMessageIsWarning: Bool {
        get { agentWorkspaceState.nativeDeveloperStorageMessageIsWarning }
        set { agentWorkspaceState.nativeDeveloperStorageMessageIsWarning = newValue }
    }
    var nativeGitRepository: URL? {
        get { agentWorkspaceState.nativeGitRepository }
        set { agentWorkspaceState.nativeGitRepository = newValue }
    }
    static let preferredVisualSkinKey = "preferredVisualSkin"
    static let auroraMotionTierKey = "auroraMotionTier"
    static let kunpengRoamModeKey = "kunpengRoamMode"
    static let threeTierSkinMigratedKey = "threeTierSkinMigratedV022"
    static let lastSeenAppVersionKey = "lastSeenAppVersion"
    static let legacyPreferenceKeys: [String] = [
        "appearancePreference",
        "developerMode",
        "menuBarMonitorConfiguration",
        "metricsRetentionDays",
        "lastAppUpdateCheckAt",
        "lastSuccessfulAppUpdateCheckAt",
        "lastCheckedLocalAppVersion",
        "localAIEnabled",
        "localModelMenuBarEnabled"
    ]

    @Published var lastTechnicalDetail = ""
    @Published var showingTechnicalDetail = false
    @Published var showingUpdateChecker = false
    @Published var appearancePreference: AppAppearancePreference = .light
    /// Default free skin is `.aurora` (original v0.20 optical glass); `.classic` is also free.
    /// Pro `.cosmic` (Astral Kunpeng 65k GPU) unlocks via offline CN1 license and supports in-memory try-on.
    @Published var preferredVisualSkin: CNVisualSkin = .aurora { didSet { syncThemeSkinContext() } }
    /// Motion tier retained for compatibility; `.cosmic` uses full 65k GPU engine, `.aurora` uses original v0.20 ~20fps core.
    @Published var auroraMotionTier: AuroraMotionTier = AppStore.snapshotAuroraMotionTierOverride() ?? .cosmicSovereign
    /// Astral Kunpeng roaming behavior under `.cosmic` flagship skin.
    @Published var kunpengRoamMode: KunpengRoamMode = AppStore.snapshotKunpengRoamModeOverride() ?? .always
    /// Strictly in-memory `.cosmic` preview state for unlicensed users; NEVER persisted to UserDefaults.
    @Published var isCosmicPreviewActive: Bool = false { didSet { syncThemeSkinContext() } }
    /// Legacy compatibility flag (hidden for free users now that v0.20 Aurora is free default).
    @Published var showingUpgradeClassicDefaultNotice: Bool = false
    /// Deterministic skin override used strictly by isolated snapshot/benchmark runners.
    @Published var forcedVisualSkinOverride: CNVisualSkin? = AppStore.snapshotVisualSkinOverride() { didSet { syncThemeSkinContext() } }
    @Published var isMainWindowVisible: Bool = !CleanNestLaunchContext.menuBarOnly { didSet { samplingDemandChanged() } }

    static func snapshotVisualSkinOverride(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> CNVisualSkin? {
        guard let raw = environment["CLEANNEST_SNAPSHOT_SKIN"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(),
              !raw.isEmpty else {
            return nil
        }
        return CNVisualSkin(rawValue: raw)
    }

    static func snapshotAuroraMotionTierOverride(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> AuroraMotionTier? {
        guard let raw = environment["CLEANNEST_SNAPSHOT_MOTION_TIER"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(),
              !raw.isEmpty else {
            return nil
        }
        switch raw {
        case "cosmicsovereign", "cosmic_sovereign", "cosmic-sovereign", "cosmic":
            return .cosmicSovereign
        case "hypernova":
            return .hypernova
        case "serene":
            return .serene
        default:
            return AuroraMotionTier(rawValue: raw)
        }
    }

    var auroraThermalLoad: Double {
        var load = 0.0
        if let sample = nativeMonitorSample {
            if sample.memoryPressureLevel == .critical {
                load = max(load, 0.92)
            } else if sample.memoryPressureLevel == .warning {
                load = max(load, 0.56)
            }
            if let temp = sample.temperatureCelsius {
                load = max(load, min(1.0, max(0.0, (temp - 58.0) / 34.0)))
            }
            if let mem = sample.memoryUsedPercent {
                load = max(load, min(1.0, max(0.0, (mem - 62.0) / 30.0)))
            }
        }
        return load
    }

    static func snapshotKunpengRoamModeOverride(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> KunpengRoamMode? {
        guard let raw = environment["CLEANNEST_SNAPSHOT_KUNPENG_ROAM"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(),
              !raw.isEmpty else {
            return nil
        }
        switch raw {
        case "always": return .always
        case "idleonly", "idle_only", "idle-only", "idle": return .idleOnly
        case "off", "none", "disabled": return .off
        default: return KunpengRoamMode(rawValue: raw)
        }
    }

    func setKunpengRoamMode(_ mode: KunpengRoamMode) {
        kunpengRoamMode = mode
        if !demoMode && proLicenseOverview.isProUnlocked {
            settings.set(mode.rawValue, forKey: Self.kunpengRoamModeKey)
        }
    }

    func setAuroraMotionTier(_ tier: AuroraMotionTier) {
        auroraMotionTier = tier
        if !demoMode && proLicenseOverview.isProUnlocked {
            settings.set(tier.rawValue, forKey: Self.auroraMotionTierKey)
        }
    }

    var effectiveVisualSkin: CNVisualSkin {
        let skin = resolvedEffectiveVisualSkin
        if CNThemeSkinContext.active != skin {
            CNThemeSkinContext.activate(skin)
        }
        return skin
    }

    /// Keeps legacy static `CNTheme` cool accents in sync with the effective skin (warm copper under `.cosmic`).
    func syncThemeSkinContext() {
        CNThemeSkinContext.activate(resolvedEffectiveVisualSkin)
    }

    private var resolvedEffectiveVisualSkin: CNVisualSkin {
        if let forcedVisualSkinOverride {
            return forcedVisualSkinOverride
        }
        if proLicenseOverview.isProUnlocked {
            return preferredVisualSkin
        }
        if isCosmicPreviewActive {
            return .cosmic
        }
        // Fail-Closed for unlicensed users: `.classic` and `.aurora` are permanently free (default `.aurora`);
        // tampered `.cosmic` in UserDefaults fails closed to free default `.aurora`.
        return (preferredVisualSkin == .classic) ? .classic : .aurora
    }

    var isShowingCosmicTryOnBanner: Bool {
        !proLicenseOverview.isProUnlocked && isCosmicPreviewActive && effectiveVisualSkin == .cosmic
    }

    func selectVisualSkin(_ skin: CNVisualSkin) {
        if proLicenseOverview.isProUnlocked {
            preferredVisualSkin = skin
            isCosmicPreviewActive = false
            showingUpgradeClassicDefaultNotice = false
            if !demoMode {
                settings.set(skin.rawValue, forKey: Self.preferredVisualSkinKey)
                settings.set(true, forKey: Self.threeTierSkinMigratedKey)
            }
        } else {
            switch skin {
            case .classic, .aurora:
                preferredVisualSkin = skin
                isCosmicPreviewActive = false
                if !demoMode {
                    settings.set(skin.rawValue, forKey: Self.preferredVisualSkinKey)
                }
            case .cosmic:
                // In-memory try-on only: NEVER persists `.cosmic` to UserDefaults.
                isCosmicPreviewActive = true
                showingUpgradeClassicDefaultNotice = false
            }
        }
    }

    func startCosmicPreview() {
        if proLicenseOverview.isProUnlocked {
            selectVisualSkin(.cosmic)
        } else {
            isCosmicPreviewActive = true
            showingUpgradeClassicDefaultNotice = false
        }
    }

    func exitCosmicPreview() {
        isCosmicPreviewActive = false
    }

    func dismissUpgradeClassicDefaultNotice() {
        showingUpgradeClassicDefaultNotice = false
    }

    /// Smoothly upgrades licensed Pro users to `.cosmic` on first three-tier launch unless
    /// they explicitly chose `.classic` or already migrated in v0.22+.
    func adoptDefaultCosmicSkinForUnlockedProIfNeeded() {
        guard proLicenseOverview.isProUnlocked else { return }
        if !demoMode && settings.bool(forKey: Self.threeTierSkinMigratedKey) {
            return
        }
        if preferredVisualSkin != .classic {
            preferredVisualSkin = .cosmic
            if !demoMode {
                settings.set(CNVisualSkin.cosmic.rawValue, forKey: Self.preferredVisualSkinKey)
            }
        }
        isCosmicPreviewActive = false
        showingUpgradeClassicDefaultNotice = false
        if !demoMode {
            settings.set(true, forKey: Self.threeTierSkinMigratedKey)
        }
    }
    /// Menu-bar-only launch must not treat the initial key window as a request
    /// to mount the main workspace. Explicit open paths set this first.
    var acceptsImplicitMainWindowPresentation: Bool = !CleanNestLaunchContext.menuBarOnly
    var openMainWindowHandler: (() -> Void)?

    /// Reclaimable bytes shown by the overview hero (all skins) and mirrored by the desktop storage card.
    var overviewReclaimableBytes: Int64 {
        cleanupHasScanned ? cleanupPotentialBytes : effectiveReclaimableCandidateBytes
    }

    var effectiveReclaimableCandidateBytes: Int64 {
        let advisorBytes = spaceAdvisorReport?.totalActionableBytes ?? 0
        return max(cleanupPotentialBytes, advisorBytes)
    }
    @Published var appUpdateState: AppUpdateState = .idle
    @Published var appUpdateDownloadState: AppUpdateDownloadState = .idle
    @Published var automaticallyChecksForUpdates = true
    @Published var lastAppUpdateCheckAt: Date?
    @Published var lastSuccessfulAppUpdateCheckAt: Date?
    @Published var nextAppUpdateAttemptAt: Date?
    @Published var appUpdateNotice: String?
    @Published var skippedAppUpdateVersionTag: String?
    @Published var appUpdateRemindLaterUntil: Date?
    @Published var appUpdateRemindLaterVersionTag: String?
    var lastCheckedLocalAppVersion: String?
    var pendingDeferredUpdatePromptRelease: GitHubReleaseInfo?
    var lastDeliveredUpdateNotificationID: String?
    var onRequestUpdateHandoffTermination: (() -> Void)?
    var activeWriteLockCacheDirectoryOverride: URL?
    var lastSyncedActiveWriteLockSummary: String?
    var activeWriteLockObserver: AnyCancellable?
    var bootstrapTask: Task<Void, Never>?
    var restoreVerifiedAppUpdateTask: Task<Void, Never>?
    var proLedgerTask: Task<Void, Never>?
    var periodicAppUpdateCheckTask: Task<Void, Never>?

    // MARK: - 0.13.0 Runtime Control Plane State
    var topologyGeneration: UInt64 = 0
    @Published var agentProcessTopology: AgentProcessTopologySnapshot = .empty {
        didSet {
            if agentProcessTopology.capturedAt != oldValue.capturedAt { topologyGeneration &+= 1 }
        }
    }
    @Published var agentProcessTopologyIsScanning = false { didSet { samplingDemandChanged() } }
    @Published var selectedOrphanProcessIDs = Set<String>()
    @Published var orphanProcessReapIsRunning = false
    @Published var orphanProcessReapMessage: String?
    @Published var orphanProcessReapMessageIsWarning = false
    @Published var lastOrphanProcessReapBatch: OrphanProcessReapBatchResult?
    @Published var pendingForceKillOrphanNodes: [AgentProcessNode] = []

    @Published var localPortRadar: LocalPortRadarSnapshot = .empty {
        didSet { if localPortRadar.capturedAt != oldValue.capturedAt { topologyGeneration &+= 1 } }
    }
    @Published var localPortRadarIsScanning = false { didSet { samplingDemandChanged() } }
    @Published var localPortRadarFilter: LocalPortRadarFilter = .all
    @Published var requestedPortRadarSearchQuery: String?
    @Published var portRadarSearchQuery = ""

    @Published var unifiedMemorySandbox: UnifiedMemorySandboxSnapshot?
    @Published var unifiedMemorySandboxIsRefreshing = false
    @Published var incidentSnapshots: [IncidentSnapshot] = []
    @Published var incidentFlightRecorderDiagnostic: String?

    @Published var macDevDoctorReport: MacDevDoctorReport?
    @Published var macDevDoctorIsScanning = false { didSet { samplingDemandChanged() } }
    @Published var hardwareLongevity: HardwareLongevitySnapshot?
    @Published var hardwareLongevityIsRefreshing = false
    @Published var selectedBrokenLaunchAgentIDs = Set<String>()
    @Published var trashingBrokenLaunchAgents = false
    @Published var launchAgentCleanupMessage: String?
    @Published var launchAgentCleanupMessageIsWarning = false
    @Published var lastLaunchAgentCleanupExecutionID: String?
    @Published var selectedBrokenSymlinkIDs = Set<String>()
    @Published var trashingBrokenSymlinks = false
    @Published var brokenSymlinkCleanupMessage: String?
    @Published var brokenSymlinkCleanupMessageIsWarning = false
    @Published var lastBrokenSymlinkCleanupExecutionID: String?

    @Published var desktopWidgetsEnabled = false { didSet { samplingDemandChanged() } }
    @Published var desktopWidgetShowMemoryCard = true
    @Published var desktopWidgetShowStorageCard = true
    @Published var desktopWidgetShowGuardCard = true
    @Published var desktopWidgetAutoDimWhenCovered = true
    @Published var desktopWidgetLockPosition = false
    @Published var desktopWidgetPositionResetToken = UUID()
    @Published var latestWidgetSnapshot: CleanNestWidgetSnapshot?
    @Published var widgetSnapshotDiagnostic: String?
    @Published var widgetSnapshotIsRefreshing = false
    @Published var runtimeGuardSummary = RuntimeGuardSummaryCache()

    // MARK: - 0.14.0 Container Virtual Disks & Xcode Simulator Deep Governance
    @Published var containerSimulatorSnapshot: ContainerSimulatorSnapshot?
    @Published var containerSimulatorIsScanning = false { didSet { samplingDemandChanged() } }
    @Published var containerSimulatorRunningAction: ContainerSimulatorActionKind?
    @Published var containerSimulatorPendingAction: ContainerSimulatorActionKind?
    @Published var containerSimulatorIsRunningTargetedAction = false
    @Published var containerSimulatorMessage: String?
    @Published var containerSimulatorMessageIsWarning = false
    var containerSimulatorRefreshID = UUID()

    let demoMode: Bool

    let commandRunner = CommandRunner()
    lazy var appUpdateInstallerValidator = AppUpdateInstallerValidator(commandRunner: commandRunner)
    let applicationScanner = ApplicationScanner()
    let agentDesktopProductInventory = AgentDesktopProductInventory()
    var agentDesktopInventoryID = UUID()
    let scannerServiceClient = ScannerServiceClient()
    let agentWorkspaceScannerServiceClient = ScannerServiceClient()
    let agentWorkspaceRecoveryService = AgentWorkspaceRecoveryService()
    let agentRuleCatalogStore = AgentRuleCatalogStore()
    let agentDependencyGraphBuilder = AgentDependencyGraphBuilder()
    let nativeDeveloperStorageInspector = NativeDeveloperStorageInspector()
    let processMemoryInspector = ProcessMemoryInspector()
    let processAttributionSampler = ProcessAttributionSampler()
    let metricsStore = MetricsStore()
    /// Retention pruning runs a full indexed DELETE; once a day is enough.
    var lastMetricsPruneDate: Date?
    let nativeSystemMonitor = NativeSystemMonitor()
    let trashService = TrashService(
        applicationRecycler: WorkspaceApplicationRecycler.recycle
    )
    let localAIRuntime = LocalModelOwnedRuntime()
    let localModelCatalog = LocalModelCatalog()
    let localModelRuntimeDiscovery = LocalModelRuntimeDiscovery()
    let agentProcessTopologyScanner = AgentProcessTopologyScanner()
    let orphanProcessReaper = OrphanProcessReaper()
    let localPortRadarScanner = LocalPortRadarScanner()
    let incidentFlightRecorder = IncidentFlightRecorder()
    let macDevDoctorScanner = MacDevDoctorScanner()
    let widgetSnapshotStore: WidgetSnapshotStore = {
        let appGroupID = (Bundle.main.object(forInfoDictionaryKey: "CleanNestWidgetAppGroup") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let mirrorURL: URL?
        if let appGroupID,
           !appGroupID.isEmpty,
           let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            mirrorURL = container.appendingPathComponent("widget-snapshot.json", isDirectory: false)
        } else {
            mirrorURL = nil
        }
        return WidgetSnapshotStore(
            primaryURL: CleanNestDataPaths.widgetSnapshot(),
            appGroupMirrorURL: mirrorURL
        )
    }()
    let appUpdateClient = GitHubAppUpdateClient()
    let loginItemService = SMAppService.loginItem(
        identifier: "com.zone.cleannest.loginitem"
    )
    let settings: UserDefaults
    var leftoverRequestID = UUID()
    var applicationUninstallRetryNodes: [ApplicationDependencyNode] = []
    var localAIProbeID = UUID()
    var activeAIRequestID = UUID()
    var cleanupRevision = 0
    var activeDiskAIRequestID = UUID()
    var diskRevision = 0
    var activeDiskAICollectionTask: Task<[String: DiskAIChildContext], Never>?
    var pendingDiskAICancellationTask: Task<[String: DiskAIChildContext], Never>?
    var fullDiskAccessProbeID = UUID()
    var didResignAfterOpeningFullDiskAccessSettings = false
    var lastFullDiskAccessSettingsOpenAttempt = Date.distantPast
    var metricsSamplingTask: Task<Void, Never>?
    var nativeMonitorTask: Task<Void, Never>?
    var nativeMonitorSamplingID = UUID()
    var quietNativePoll = QuietNativePoll()
    var nextQuietNativeSample = ContinuousClock.now
    var sleepGeneration: UInt64 = 0
    var systemSleeping = false
    var displaySleeping = false
    let monitorSleeping = CurrentValueSubject<Bool, Never>(false)
    var wakeBoundary = Date.distantPast
    var modelPopoverVisible = false { didSet { samplingDemandChanged() } }
    var monitoringQuiet = false
    var nextQuietGuardRefresh = ContinuousClock.now.advanced(by: .seconds(300))
    var monitoringStarted = false
    var isMenuBarPopoverVisible = false { didSet { samplingDemandChanged() } }
    /// Cluster-frequency and thermal-series sampling. Stays off while a
    /// menu-bar-only process has neither the main window nor the popover.
    var thermalDetailSamplingEnabled = false
    /// Off until the user turns it on. Launch does not register a helper.
    let thermalCoordinator: ThermalControlCoordinator
    @Published var thermalAutopilotEnabled = false { didSet { samplingDemandChanged() } }
    @Published var thermalCurveChoiceRaw = "strong"
    @Published var thermalControlLeaseRaw = "fifteenMinutes"
    var thermalAutopilotEngine = ThermalAutopilotEngine()
    @Published var thermalLicenseTierKey = "未激活"
    @Published var thermalLicenseSuffix = ""
    @Published var thermalLicenseSeats = 0
    @Published var thermalHelperStatusKey = "未安装"
    @Published var thermalFanless = false
    @Published var thermalControlMessage = ""
    @Published var thermalEscortActive = false { didSet { samplingDemandChanged() } }
    @Published var thermalFansLinked = true
    var thermalExpiryTask: Task<Void, Never>?
    @Published var thermalLeaseDeadline: Date? {
        didSet {
            thermalExpiryTask?.cancel()
            guard let deadline = thermalLeaseDeadline, !demoMode else { thermalExpiryTask = nil; return }
            thermalExpiryTask = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow))) } catch { return }
                guard let self, !self.hasShutdownForTermination, deadline == self.thermalLeaseDeadline else { return }
                self.noteThermalLeaseClock(Date())
            }
        }
    }
    @Published var thermalCustomPoints: [ThermalCurvePoint] = ThermalControlCurve.balanced.points
    @Published var thermalFanPercents: [Double] = []
    var thermalManualPercent: Double? { didSet { samplingDemandChanged() } }
    var thermalControlInFlight = false { didSet { samplingDemandChanged() } }
    var thermalControlRequestID = UUID()
    var thermalSuspended = false

    // MARK: - Pro Cockpit State & Services
    let proLicenseGate: ProLicenseGate
    @Published var pendingAgentOptimizationPlans: [PendingAgentOptimizationPlan] = []
    @Published var activeAgentApprovalPlanID: String?
    @Published var agentAutopilotActionInFlight: Bool = false
    @Published var deferredCleanupQueueItems: [DeferredCleanupQueueItem] = []
    @Published var proPreferenceLedger: ProPreferenceLedger = ProPreferenceLedger()
    @Published var agentAutopilotSkillStatuses: [AgentAutopilotSkillTargetStatus] = []
    @Published var agentAutopilotBrokerRunning: Bool = false
    @Published var agentAutopilotMessage: String?
    @Published var agentAutopilotMessageIsWarning: Bool = false
    var dismissedAgentApprovalPlanIDs: Set<String> = []
    var agentAutopilotPreferenceStore: ProPreferenceLedgerStore?
    var agentAutopilotDeferredQueue: DeferredCleanupQueueService?
    var agentAutopilotPlanStore: PendingAgentOptimizationPlanStore?
    var agentAutopilotEngine: ProAutopilotExecutionEngine?
    var agentAutopilotBroker: ProAutopilotIPCBrokerServer?
    var agentAutopilotObservers: [NSObjectProtocol] = []
    let proValueLedgerStore = ProValueLedgerStore()
    let proTurboCoordinator = LLMTurboCoordinator()
    let proModelCoWDeduplicator = APFSModelCoWDeduplicator()
    let proAutopilotService = ProAutopilotAndPolicyService()
    let proBandwidthProbe = SiliconBandwidthProbe()

    @Published var proLicenseOverview: ProLicenseOverview = .unlicensed { didSet { syncThemeSkinContext() } }
    @Published var proValueLedger: ProValueLedgerSnapshot = ProValueLedgerSnapshot()
    @Published var selectedProSection: ProCockpitSection = .turboAndTelemetry
    @Published var proBandwidthSnapshot: MemoryBandwidthSnapshot?
    @Published var proBandwidthChannelAvailable = false
    @Published var proWiredVRAMGuard: WiredVRAMGuardRecommendation?
    @Published var proTurboPlan: LLMTurboPlan?
    @Published var proTurboJournal: TurboSessionJournal?
    @Published var proSelectedOrphanIDs = Set<String>()
    @Published var proSelectedBackgroundAppIDs = Set<String>()
    @Published var proSuggestedOrphanIDs = Set<String>()
    @Published var proSuggestedBackgroundAppIDs = Set<String>()
    var proTurboOrphanDraft = SelectionDraftController<String>()
    var proTurboAppDraft = SelectionDraftController<String>()
    @Published var proAutopilotDraftController = AutomationPolicyDraftController()
    @Published var proTurboLinkThermalEscort = false
    @Published var proModelVaultReport: AIModelVaultScanReport?
    @Published var proModelVaultIsScanning = false { didSet { samplingDemandChanged() } }
    @Published var proSameVolumeSpacePlan: SameVolumeSpacePlan?
    @Published var proModelCoWLedgerEntries: [ModelCoWDedupLedgerEntry] = []
    @Published var proCompletedDedupGroupIDs: [String] = []
    @Published var proLastModelDedupVolumeFreeDeltaBytes: Int64?
    @Published var proLastTurboMeasuredBeforeAvailableBytes: Int64?
    @Published var proLastTurboMeasuredAfterAvailableBytes: Int64?
    @Published var proAutopilotEnabled = false
    @Published var proAutopilotMode: ProAutopilotMode = .dryRunAlert
    @Published var proAutopilotDiskThresholdPercent: Int = 15
    @Published var proAutopilotRetentionDays: Int = 14
    @Published var proAutopilotOrphanReapEnabled = true
    @Published var proAutopilotOrphanExitConfirmed = false
    @Published var proAutopilotThermalPreset: ProThermalPreset = .strong
    @Published var proAutopilotADEDriftTolerance: Int = 5
    @Published var proLastTurboReplayBoundary: SessionReplayBoundary?
    @Published var spaceSelectionCoordinator = SpaceSelectionCoordinator()
    @Published var lastConfirmedExecutionPlan: ConfirmedExecutionPlan?
    @Published var pendingCleanupConfirmationPlan: ConfirmedExecutionPlan?
    @Published var pendingOrphanReapConfirmationPlan: ConfirmedExecutionPlan?
    @Published var pendingUninstallConfirmationPlan: ConfirmedExecutionPlan?
    @Published var lastExecutionBatchReceipt: ExecutionBatchReceipt?
    @Published var lastSpaceMetricsSummary: UnifiedSpaceMetricsSummary?
    var telemetryVisibilityCoordinator = TelemetrySurfaceVisibilityCoordinator()
    var suppressNextAutomaticScanForHistory = false
    @Published var proAppliedTeamPolicy: ProTeamPolicyPack?
    @Published var proLastAutopilotResult: ProAutopilotPassResult?
    @Published var proFloatingHUDEnabled = false { didSet { samplingDemandChanged() } }
    @Published var proIsExecutingAction = false { didSet { samplingDemandChanged() } }
    @Published var proActionMessage: String?
    @Published var proActionMessageIsWarning = false
    @Published var proActivationFocusRequestID = UUID()
    @Published var proActivationPromptHint: String?

    var proCockpitReleaseTask: Task<Void, Never>?
    var bandwidthConsumers = Set<TelemetryConsumerSurface>()
    var bandwidthGeneration: UInt64 = 0
    var proBandwidthSamplingTask: Task<Void, Never>?
    var activeLocalModelDescriptorsRefreshTask: Task<Void, Never>?
    let descriptorGenerationChanged = PassthroughSubject<Void, Never>()
    var activeLocalModelDescriptorsGeneration: UInt64 = 0 {
        didSet { descriptorGenerationChanged.send() }
    }
    var proAutopilotBackgroundTask: Task<Void, Never>?
    var proAutopilotBackgroundPassExecuting = false { didSet { samplingDemandChanged() } }
    var hasShutdownForTermination = false
    var proModelVaultScanTask: Task<AIModelVaultScanReport, Never>?
    var proLedgerRequest = UUID()
    var volumePlanRequest = UUID()
    @Published var volumeReceipt: VolumeReceipt?
    var proModelVaultScanID = UUID()
    var proTurboRefreshID = UUID()
    var isSystemStatusProcessTabVisible = false
    var liveProcessSamplingTask: Task<Void, Never>?
    var liveProcessSamplingID = UUID()
    var activeCleanupScanTask: Task<Void, Never>? { didSet { samplingDemandChanged() } }
    var activeDiskScanTask: Task<Void, Never>? { didSet { samplingDemandChanged() } }
    var activeMaintenanceTask: Task<Void, Never>? { didSet { samplingDemandChanged() } }
    var maintenanceTokenLock = MaintenanceOperationTokenLock()
    var hasLoadedMaintenanceHistory = false
    var appUpdateCheckID = UUID()
    var appUpdateCheckIsAutomatic = false
    var appUpdateDownloadID = UUID()
    var appUpdateDownloadTask: Task<Void, Never>?
    var automaticAppUpdateCheckTask: Task<Void, Never>?
    var hasScheduledInitialAppUpdateCheck = false
    var verifiedAppUpdatePackage: VerifiedAppUpdatePackage?
    var lastSuccessfulAppUpdateState: AppUpdateState?
    var appUpdateInstallerOpenIsInFlight = false
    var localModelDiscoveryID = UUID()
    var localModelRuntimeMonitorTask: Task<Void, Never>?
    var agentWorkspaceMonitorTask: Task<Void, Never>?
    var activeAgentWorkspaceScanTask: Task<AgentWorkspaceScannerResponse, Error>? { didSet { samplingDemandChanged() } }
    var agentWorkspaceReleaseTask: Task<Void, Never>?
    var systemStatusReleaseTask: Task<Void, Never>?
    var runtimeProcessReleaseTask: Task<Void, Never>?
    var portRadarReleaseTask: Task<Void, Never>?
    var mainWindowReleaseTask: Task<Void, Never>?
    var widgetSnapshotSyncTask: Task<Void, Never>?
    var runtimeProcessRefreshID = UUID()
    var portRadarRefreshID = UUID()
    var memorySandboxRefreshID = UUID()
    var devDoctorRefreshID = UUID()
    var hardwareLongevityRefreshID = UUID()
    var widgetSnapshotRefreshID = UUID()
    var lastWidgetKitTimelineReloadAt: Date?
    var systemStatusPhaseLock = SystemStatusRefreshPhaseLock()
    var hasLoadedIncidentSnapshots = false
    var hasLoadedWidgetSnapshot = false
    var lastSubItemByWorkspace: [PrimaryWorkspace: SidebarItem] = [:]
    var systemAlertTimeline = SystemAlertTimeline()
    @Published var lastAlertSaveFailure: String?
    var systemAlertPersistenceTask: Task<Void, Never>?
    var agentWorkspaceScanID = UUID()
    var pendingAgentWorkspaceDetailProvider: AgentWorkspaceProvider?
    var applicationIsActive = true
    var activeLifecyclePage: SidebarItem?
    var hasLoadedEvolutionMemory = false
    var hasLoadedDiskManualDecisions = false
    var hasLoadedAgentWorkspaceRecoveryRecords = false

    init(
        settings settingsOverride: UserDefaults? = nil,
        demoModeOverride: Bool? = nil,
        startBackgroundTasks: Bool = true,
        proLicenseGate: ProLicenseGate = ProLicenseGate()
    ) {
        let isDemo = demoModeOverride ?? (ProcessInfo.processInfo.environment["CLEANNEST_DEMO"] == "1")
        let settings: UserDefaults
        if let settingsOverride {
            settings = settingsOverride
        } else if isDemo || CleanNestLaunchContext.isSnapshotOrDemoRun {
            settings = EphemeralSnapshotDefaults()
        } else {
            settings = .standard
        }
        self.settings = settings
        self.proLicenseGate = proLicenseGate
        demoMode = isDemo
        thermalCoordinator = ThermalControlCoordinator(demoMode: isDemo)
        agentRuleCatalog = .builtIn
        agentRuleCatalogSource = .builtIn
        agentRuleCatalogDiagnostic = "正在使用随 App 发布并经过测试的内置规则。"

        let existingLastSeenVersion = settings.string(forKey: Self.lastSeenAppVersionKey)
        if !isDemo {
            proLicenseOverview = proLicenseGate.currentOverview()
        }
        if let savedSkin = settings.string(forKey: Self.preferredVisualSkinKey),
           let parsedSkin = CNVisualSkin(rawValue: savedSkin) {
            preferredVisualSkin = parsedSkin
        } else {
            preferredVisualSkin = proLicenseOverview.isProUnlocked ? .cosmic : .aurora
        }
        if proLicenseOverview.isProUnlocked {
            adoptDefaultCosmicSkinForUnlockedProIfNeeded()
        }
        // `didSet` observers do not fire for assignments inside the declaring class's own `init`, so the
        // process-wide `CNThemeSkinContext` must be synced explicitly once the skin inputs are resolved
        // (license, saved preference, snapshot `forcedVisualSkinOverride`).
        syncThemeSkinContext()
        if Self.snapshotAuroraMotionTierOverride() == nil,
           let savedTier = settings.string(forKey: Self.auroraMotionTierKey),
           let parsedTier = AuroraMotionTier(rawValue: savedTier) {
            auroraMotionTier = parsedTier
        }
        if Self.snapshotKunpengRoamModeOverride() == nil,
           let savedRoam = settings.string(forKey: Self.kunpengRoamModeKey),
           let parsedRoam = KunpengRoamMode(rawValue: savedRoam) {
            kunpengRoamMode = parsedRoam
        }
        if !isDemo && existingLastSeenVersion != CleanNestVersion.current {
            settings.set(CleanNestVersion.current, forKey: Self.lastSeenAppVersionKey)
        }
        if let snapshotBanner = ProcessInfo.processInfo.environment["CLEANNEST_SNAPSHOT_BANNER"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() {
            switch snapshotBanner {
            case "upgrade":
                showingUpgradeClassicDefaultNotice = true
                isCosmicPreviewActive = false
            case "tryon":
                isCosmicPreviewActive = true
                showingUpgradeClassicDefaultNotice = false
            default:
                break
            }
            syncThemeSkinContext()
        }
        if settings.object(forKey: "developerMode") != nil {
            developerMode = settings.bool(forKey: "developerMode")
        }
        if let savedAppearance = settings.string(forKey: "appearancePreference"),
           let parsedAppearance = AppAppearancePreference(rawValue: savedAppearance) {
            appearancePreference = parsedAppearance
        }
        if !demoMode {
            if settings.object(forKey: "projectArtifactMinimumInactiveDays") != nil {
                let storedDays = settings.integer(forKey: "projectArtifactMinimumInactiveDays")
                projectArtifactMinimumInactiveDays = ProjectArtifactScanConfiguration.supportedInactiveDayOptions.contains(storedDays)
                    ? storedDays
                    : ProjectArtifactScanConfiguration.defaultMinimumInactiveDays
            }
        }
        if settings.object(forKey: "localAIEnabled") != nil {
            localAIEnabled = settings.bool(forKey: "localAIEnabled")
        }
        if settings.object(forKey: "localModelMenuBarEnabled") != nil {
            localModelMenuBarEnabled = settings.bool(forKey: "localModelMenuBarEnabled")
        }
        if !demoMode, settings.object(forKey: "thermalAutopilotEnabled") != nil {
            thermalAutopilotEnabled = settings.bool(forKey: "thermalAutopilotEnabled")
            thermalCoordinator.thermalAutopilotEnabled = thermalAutopilotEnabled
        }
        if !demoMode, let data = settings.data(forKey: "thermalCustomCurvePoints"),
           let points = try? JSONDecoder().decode([ThermalCurvePoint].self, from: data),
           let curve = ThermalControlCurve(points: points, interpolation: .linear) {
            thermalCustomPoints = curve.points
        }
        if !demoMode, settings.object(forKey: "thermalFansLinked") != nil {
            thermalFansLinked = settings.bool(forKey: "thermalFansLinked")
        }
        if !demoMode, let savedCurve = settings.string(forKey: "thermalCurveChoice"),
           let choice = ThermalCurveChoice(rawValue: savedCurve) {
            thermalCurveChoiceRaw = savedCurve
            thermalCoordinator.thermalCurveChoiceRaw = savedCurve
            var configuration = thermalAutopilotEngine.configuration
            configuration.curve = resolvedThermalCurve(choice)
            thermalAutopilotEngine.configuration = configuration
            thermalCoordinator.thermalAutopilotEngine.configuration = configuration
        }
        if !demoMode, let savedLease = settings.string(forKey: "thermalControlLease"),
           ThermalControlLease(rawValue: savedLease) != nil {
            thermalControlLeaseRaw = savedLease
            thermalCoordinator.thermalControlLeaseRaw = savedLease
        }
        if settings.object(forKey: "metricsRetentionDays") != nil {
            metricsRetentionDays = Self.validMetricsRetentionDays(
                settings.integer(forKey: "metricsRetentionDays")
            )
        }
        if let data = settings.data(forKey: "menuBarMonitorConfiguration"),
           let saved = try? JSONDecoder().decode(MenuBarMonitorConfiguration.self, from: data) {
            menuBarConfiguration = saved.normalized
        }
        if settings.object(forKey: "automaticallyChecksForUpdates") != nil {
            automaticallyChecksForUpdates = settings.bool(forKey: "automaticallyChecksForUpdates")
        }
        if !demoMode {
            if settings.object(forKey: "proAutopilotEnabled") != nil {
                proAutopilotEnabled = settings.bool(forKey: "proAutopilotEnabled")
            }
            if let rawMode = settings.string(forKey: "proAutopilotMode"),
               let parsedMode = ProAutopilotMode(rawValue: rawMode) {
                proAutopilotMode = parsedMode
            }
            if settings.object(forKey: "proAutopilotDiskThresholdPercent") != nil {
                let stored = settings.integer(forKey: "proAutopilotDiskThresholdPercent")
                if ProTeamPolicyPack.diskThresholdRange.contains(stored) {
                    proAutopilotDiskThresholdPercent = stored
                }
            }
            if settings.object(forKey: "proAutopilotRetentionDays") != nil {
                let stored = settings.integer(forKey: "proAutopilotRetentionDays")
                if ProTeamPolicyPack.retentionDaysRange.contains(stored) {
                    proAutopilotRetentionDays = stored
                }
            }
            if settings.object(forKey: "proAutopilotOrphanReapEnabled") != nil {
                proAutopilotOrphanReapEnabled = settings.bool(forKey: "proAutopilotOrphanReapEnabled")
            }
            if settings.object(forKey: "proAutopilotOrphanExitConfirmed") != nil {
                proAutopilotOrphanExitConfirmed = proAutopilotOrphanReapEnabled
                    && settings.bool(forKey: "proAutopilotOrphanExitConfirmed")
            }
            if let rawPreset = settings.string(forKey: "proAutopilotThermalPreset"),
               let parsedPreset = ProThermalPreset(rawValue: rawPreset) {
                proAutopilotThermalPreset = parsedPreset
            }
            if settings.object(forKey: "proAutopilotADEDriftTolerance") != nil {
                let stored = settings.integer(forKey: "proAutopilotADEDriftTolerance")
                if ProTeamPolicyPack.adeDriftToleranceRange.contains(stored) {
                    proAutopilotADEDriftTolerance = stored
                }
            }
            if settings.object(forKey: "proTurboLinkThermalEscort") != nil {
                proTurboLinkThermalEscort = settings.bool(forKey: "proTurboLinkThermalEscort")
            }
            // Note: proFloatingHUDEnabled is intentionally not persisted as auto-open
            // on --menubar-only cold launch to keep resident memory strictly < 50 MiB.
            if !CleanNestLaunchContext.menuBarOnly,
               settings.object(forKey: "proFloatingHUDEnabled") != nil {
                proFloatingHUDEnabled = settings.bool(forKey: "proFloatingHUDEnabled")
            }
        }
        if !demoMode {
            if settings.object(forKey: "desktopWidgetsEnabled") != nil {
                desktopWidgetsEnabled = settings.bool(forKey: "desktopWidgetsEnabled")
            }
            if settings.object(forKey: "desktopWidgetShowMemoryCard") != nil {
                desktopWidgetShowMemoryCard = settings.bool(forKey: "desktopWidgetShowMemoryCard")
            }
            if settings.object(forKey: "desktopWidgetShowStorageCard") != nil {
                desktopWidgetShowStorageCard = settings.bool(forKey: "desktopWidgetShowStorageCard")
            }
            if settings.object(forKey: "desktopWidgetShowGuardCard") != nil {
                desktopWidgetShowGuardCard = settings.bool(forKey: "desktopWidgetShowGuardCard")
            }
            if settings.object(forKey: "desktopWidgetAutoDimWhenCovered") != nil {
                desktopWidgetAutoDimWhenCovered = settings.bool(forKey: "desktopWidgetAutoDimWhenCovered")
            }
            if settings.object(forKey: "desktopWidgetLockPosition") != nil {
                desktopWidgetLockPosition = settings.bool(forKey: "desktopWidgetLockPosition")
            }
        }
        lastAppUpdateCheckAt = settings.object(forKey: "lastAppUpdateCheckAt") as? Date
        lastSuccessfulAppUpdateCheckAt = settings.object(forKey: "lastSuccessfulAppUpdateCheckAt") as? Date
        nextAppUpdateAttemptAt = settings.object(forKey: "nextAppUpdateAttemptAt") as? Date
        skippedAppUpdateVersionTag = settings.string(forKey: "skippedAppUpdateVersionTag")
        appUpdateRemindLaterUntil = settings.object(forKey: "appUpdateRemindLaterUntil") as? Date
        appUpdateRemindLaterVersionTag = settings.string(forKey: "appUpdateRemindLaterVersionTag")
        lastCheckedLocalAppVersion = settings.string(forKey: "lastCheckedLocalAppVersion")
        if demoMode { automaticallyChecksForUpdates = false }
        if !demoMode && startBackgroundTasks {
            restoreVerifiedAppUpdateTask = Task { [weak self] in
                await self?.restoreVerifiedAppUpdatePackage()
            }
        }
        refreshLaunchAtLoginStatus()
        localAIEndpoint = settings.string(forKey: "localAIEndpoint") ?? "http://127.0.0.1:8080/v1"
        localAIServiceModelID = settings.string(forKey: "localAIServiceModelID") ?? ""
        // A model is a user-replaceable runtime dependency. Never silently
        // prefer a vendor or architecture when no model has been selected.
        localAIModelPath = settings.string(forKey: "localAIModelPath") ?? ""
        localAIExecutablePath = settings.string(forKey: "localAIExecutablePath")
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".mlx-env/bin/mlx_lm.server")
                .path
        if !localAIEnabled { localAIServiceState = .disabled }
        localAIRuntime.onTermination = { [weak self] status in
            guard let self else { return }
            self.localAIProcessOwned = false
            guard self.localAIEnabled else { return }
            switch self.localAIServiceState {
            case .disabled, .stopping:
                break
            default:
                // A probe can finish just before the process-exit callback. Invalidate
                // that result so a dead owned service cannot be restored as ready.
                self.localAIProbeID = UUID()
                let detail = CNL10n.format("CleanNest 启动的模型进程已退出（状态 %@）", String(describing: status))
                self.localAIServiceState = .unavailable(detail)
                self.localAIDiagnostic = detail
            }
            Task { await self.refreshLocalModelRuntimes() }
        }
        if demoMode {
            // Demo and screenshot runs must never inherit a user's persisted
            // activity, learning, model catalog, or disk-capacity data.
            activities = []
            evolutionMemory = EvolutionMemory()
            seedDemoData()
            activityLifetimeTotals = ActivityLifetimeTotals(entries: activities)
            hasLoadedEvolutionMemory = true
            hasLoadedDiskManualDecisions = true
            hasLoadedAgentWorkspaceRecoveryRecords = true
        } else if startBackgroundTasks {
            loadWorkspaceRoots(settings.stringArray(forKey: "optedInWorkspaceRoots") ?? [])
            startHistoryLoad()
            loadCleanupExecutionLedger()
            refreshDiskCapacity()
        }
        if !demoMode {
            activeWriteLockObserver = objectWillChange
                .debounce(for: .milliseconds(120), scheduler: RunLoop.main)
                .sink { [weak self] _ in
                    guard let self, !self.hasShutdownForTermination else { return }
                    self.syncActiveWriteOperationLock()
                    self.presentDeferredUpdatePromptIfIdle()
                }
        }
        if !demoMode && startBackgroundTasks && !CleanNestLaunchContext.isSnapshotOrDemoRun {
            startAgentAutopilotServices()
        }
        if startBackgroundTasks {
            bootstrapTask = Task { [weak self] in
                await self?.bootstrap()
            }
        }
    }

    var selectedCleanupCandidates: [CleanupCandidate] {
        cleanupCandidates.filter {
            selectedCleanupIDs.contains($0.id) && $0.isSelectableInCleanupUI
        }
    }

    var selectedCleanupBytes: Int64 {
        selectedCleanupCandidates.reduce(0) { $0 + $1.allocatedBytes }
    }

    var selectedCleanupCount: Int {
        selectedCleanupCandidates.count
    }

    var cleanupBasketSummary: CleanupBasketSummary {
        CleanupBasketSummary(
            candidates: cleanupCandidates,
            selectedIDs: selectedCleanupIDs,
            currentFreeBytes: diskFreeBytes
        )
    }

    var selectedAgentWorkspaceCandidates: [AgentWorkspaceActionCandidate] {
        guard let snapshot = agentWorkspaceSnapshot else { return [] }
        return snapshot.actionCandidates.filter { selectedAgentWorkspaceCandidateIDs.contains($0.id) }
    }

    var selectedAgentWorkspaceBytes: Int64 {
        selectedAgentWorkspaceCandidates.reduce(0) { partial, candidate in
            let bytes = max(0, candidate.identity.allocatedBytes)
            return partial > Int64.max - bytes ? Int64.max : partial + bytes
        }
    }

    var cleanupScreenshotCount: Int {
        cleanupCandidates.reduce(0) { $0 + ($1.kind == .screenshot ? 1 : 0) }
    }

    var selectedPersonalCleanupCount: Int {
        selectedCleanupCandidates.reduce(0) {
            $0 + ($1.kind.isPersonalFile ? 1 : 0)
        }
    }

    var selectedDuplicateCleanupCount: Int {
        selectedCleanupCandidates.reduce(0) {
            $0 + ($1.duplicateEvidence != nil ? 1 : 0)
        }
    }

    var projectArtifactCandidates: [CleanupCandidate] {
        cleanupCandidates.filter { $0.kind == .projectArtifact }
    }

    var selectedProjectArtifactCleanupCount: Int {
        selectedCleanupCandidates.reduce(0) {
            $0 + ($1.kind == .projectArtifact ? 1 : 0)
        }
    }

    var selectedXcodeArchiveCleanupCount: Int {
        selectedCleanupCandidates.reduce(0) {
            $0 + ($1.kind == .xcodeArchive ? 1 : 0)
        }
    }

    var selectedOrphanedLeftoverBytes: Int64 {
        orphanedLeftovers
            .filter { selectedOrphanedLeftoverIDs.contains($0.id) }
            .reduce(0) { partial, item in
                let bytes = max(0, item.allocatedBytes)
                return partial > Int64.max - bytes ? Int64.max : partial + bytes
            }
    }

    func makeCleanupTrashService() async -> TrashService {
        await workspaceValidationTask?.value
        let roots = optedInWorkspaceRoots
        return await Task.detached(priority: .userInitiated) {
            TrashService(
                policy: SafePathPolicy(optedInWorkspaceRoots: roots),
                applicationRecycler: WorkspaceApplicationRecycler.recycle
            )
        }.value
    }

    var filteredApplications: [InstalledApplication] {
        let query = applicationSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching: [InstalledApplication]
        if query.isEmpty {
            matching = applications
        } else {
            matching = applications.filter {
                $0.name.localizedCaseInsensitiveContains(query)
                    || ($0.bundleIdentifier?.localizedCaseInsensitiveContains(query) ?? false)
            }
        }
        return ApplicationScanner.sort(matching, by: applicationSortOrder)
    }

    var commandPaletteEntityIndex: CommandPaletteEntityIndex {
        CommandPaletteEntityIndex(
            applications: applications,
            localModelEntries: localModelStorageLedger.entries,
            detectedAgents: agentWorkspaceSnapshot?.detectedAgents ?? [],
            cachedAgentSummary: agentWorkspaceSnapshot == nil ? agentWorkspaceState.cachedSummary : nil,
            systemDataItems: systemDataState.report?.items ?? []
        )
    }

    var cleanupPotentialBytes: Int64 {
        cleanupCandidates.reduce(0) { $0 + $1.allocatedBytes }
    }

    var isWorking: Bool { phase.isBusy }

    var fullDiskAccessProbePassed: Bool {
        fullDiskAccessProbeResult == .accessible
    }

    var currentDiskTraversalMayRequireFullDiskAccess: Bool { diskPresentation?.requiresAccess ?? true }
    var currentDiskTargetIsDirectlyProtected: Bool { diskPresentation?.protected ?? true }
    var startupDiskDisplayName: String { diskPresentation?.name ?? "Macintosh HD" }

    var diskCapacityReconciliation: DiskCapacityReconciliation? {
        guard let diskVolumeSnapshot,
              let report = diskPartialReport ?? diskReport else { return nil }
        return DiskCapacityReconciliation(
            volume: diskVolumeSnapshot,
            classifiedBytes: report.totalBytes
        )
    }

    var currentDiskTraversalIsBlocked: Bool {
        currentDiskTargetIsDirectlyProtected && !fullDiskAccessProbePassed
    }

    var diskPrivacyNoticeDetail: String? {
        if let diskPrivacyBlockMessage { return diskPrivacyBlockMessage }
        if diskPresentation != nil && currentDiskTraversalIsBlocked {
            if fullDiskAccessProbeIsRunning {
                return "正在检测受保护目录访问权限；完成前不会进入该隐私目录。"
            }
            return "当前所选目录本身属于受 macOS 保护的应用或隐私数据目录。请先在系统设置中开启完全磁盘访问权限，或返回上级分析其余可读目录。"
        }
        if let skipped = diskScanCoverage?.skippedProtectedSubtreeCount,
           skipped > 0,
           !fullDiskAccessProbePassed {
            return CNL10n.format(
                "已完成免授权快速分析，自动跳过 %d 个受 macOS 保护的隐私子目录（零连续弹窗）。如需统计应用沙盒与缓存全量体积，可开启完全磁盘访问后补扫。",
                skipped
            )
        }
        return nil
    }

    var diskPrivacyNoticeWasBlocked: Bool {
        diskPrivacyBlockMessage != nil
    }

    func diskFreeSpaceBytes() async -> Int64 {
        await currentDiskCapacity()?.free ?? 0
    }

    func relieveAllocatorPressure() async -> UInt64 {
        await Task.detached(priority: .utility) {
            UInt64(malloc_zone_pressure_relief(nil, 0))
        }.value
    }

    nonisolated static func reportableByteCount(_ bytes: UInt64) -> Int64 {
        bytes > UInt64(Int64.max) ? Int64.max : Int64(bytes)
    }

    static var demoUpdateRelease: GitHubReleaseInfo {
        let version = SemanticVersion(parsing: "99.0.0")!
        let package = AppUpdatePackage(
            name: "CleanNest-99.0.0-999.pkg",
            downloadURL: URL(string: "https://github.com/n9896027/CleanNest/releases/download/v99.0.0/CleanNest-99.0.0-999.pkg")!,
            byteCount: 20_000_000,
            sha256: String(repeating: "0", count: 64)
        )
        return GitHubReleaseInfo(
            version: version,
            tagName: "v99.0.0",
            title: "CleanNest 99.0.0 演示更新",
            notes: "这是用于验收更新界面的合成版本，不会访问网络，也不会下载或安装任何文件。",
            pageURL: URL(string: "https://github.com/n9896027/CleanNest/releases")!,
            publishedAt: nil,
            installerPackage: package
        )
    }

    static func validMetricsRetentionDays(_ days: Int) -> Int {
        [7, 30, 90, 365].min { abs($0 - days) < abs($1 - days) } ?? 30
    }

    nonisolated static func diskCapacity() -> (total: Int64, free: Int64)? {
        let path = FileManager.default.homeDirectoryForCurrentUser.path
        guard let attributes = try? FileManager.default.attributesOfFileSystem(forPath: path) else {
            return nil
        }
        guard let total = attributes[.systemSize] as? NSNumber,
              let free = attributes[.systemFreeSize] as? NSNumber else { return nil }
        return (total.int64Value, free.int64Value)
    }

    func currentDiskCapacity() async -> (total: Int64, free: Int64)? {
        await Task.detached(priority: .utility) { Self.diskCapacity() }.value
    }

    func refreshDiskCapacity() {
        diskGeneration &+= 1
        let token = diskGeneration
        Task { [weak self] in
            guard let self, let capacity = await self.currentDiskCapacity(),
                  token == self.diskGeneration else { return }
            if self.diskTotalBytes != capacity.total { self.diskTotalBytes = capacity.total }
            if self.diskFreeBytes != capacity.free { self.diskFreeBytes = capacity.free }
        }
    }
}

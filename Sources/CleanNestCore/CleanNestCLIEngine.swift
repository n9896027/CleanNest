import Foundation

public enum CleanNestCLICommand: Equatable, Sendable {
    case status(json: Bool)
    case ports(port: Int?, worktreesOnly: Bool, lanOnly: Bool, json: Bool)
    case orphans(json: Bool)
    case doctor(json: Bool)
    case containers(json: Bool)
    case advisor(json: Bool, fast: Bool)
    case ade(json: Bool)
    case scan(dryRun: Bool, json: Bool)
    case version(json: Bool)
    case help(topic: String?)
}

public enum CleanNestCLIParseError: LocalizedError, Equatable, Sendable {
    case unknownCommand(String)
    case unknownFlag(command: String, flag: String)
    case missingValue(flag: String)
    case invalidPort(String)
    case unexpectedArgument(command: String, argument: String)

    public var errorDescription: String? {
        switch self {
        case .unknownCommand(let command):
            return "Unknown command '\(command)'. CleanNest CLI is strictly read-only. Run 'cleannest --help' for supported commands."
        case .unknownFlag(let command, let flag):
            return "Unknown option '\(flag)' for 'cleannest \(command)'. Run 'cleannest --help' for usage."
        case .missingValue(let flag):
            return "Option '\(flag)' requires a value."
        case .invalidPort(let raw):
            return "Invalid port '\(raw)'. Expected an integer between 1 and 65535."
        case .unexpectedArgument(let command, let argument):
            return "Unexpected argument '\(argument)' for 'cleannest \(command)'."
        }
    }
}

public struct CleanNestCLIResult: Equatable, Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String, stderr: String = "") {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

public enum CleanNestCLIParser {
    /// Single source of truth for top-level `cleannest` CLI subcommand verbs.
    public static let supportedVerbs: Set<String> = [
        "status",
        "ports",
        "orphans",
        "doctor",
        "containers",
        "advisor",
        "scan",
        "ade",
        "version",
        "help"
    ]

    public static func parse(_ arguments: [String]) throws -> CleanNestCLICommand {
        guard let first = arguments.first else {
            return .help(topic: nil)
        }

        let rest = Array(arguments.dropFirst())
        switch first {
        case "-h", "--help", "help":
            return .help(topic: rest.first)

        case "-v", "--version", "version":
            var json = false
            for arg in rest {
                switch arg {
                case "--json": json = true
                case "-h", "--help": return .help(topic: "version")
                default:
                    if arg.hasPrefix("-") {
                        throw CleanNestCLIParseError.unknownFlag(command: "version", flag: arg)
                    }
                    throw CleanNestCLIParseError.unexpectedArgument(command: "version", argument: arg)
                }
            }
            return .version(json: json)

        case "status":
            var json = false
            for arg in rest {
                switch arg {
                case "--json": json = true
                case "-h", "--help": return .help(topic: "status")
                default:
                    if arg.hasPrefix("-") {
                        throw CleanNestCLIParseError.unknownFlag(command: "status", flag: arg)
                    }
                    throw CleanNestCLIParseError.unexpectedArgument(command: "status", argument: arg)
                }
            }
            return .status(json: json)

        case "ports":
            var port: Int?
            var worktreesOnly = false
            var lanOnly = false
            var json = false
            var index = 0
            while index < rest.count {
                let arg = rest[index]
                switch arg {
                case "--json":
                    json = true
                case "--worktrees-only":
                    worktreesOnly = true
                case "--lan-only":
                    lanOnly = true
                case "-h", "--help":
                    return .help(topic: "ports")
                case "--port":
                    index += 1
                    guard index < rest.count else {
                        throw CleanNestCLIParseError.missingValue(flag: "--port")
                    }
                    port = try parsePort(rest[index])
                default:
                    if arg.hasPrefix("--port=") {
                        let raw = String(arg.dropFirst("--port=".count))
                        port = try parsePort(raw)
                    } else if arg.hasPrefix("-") {
                        throw CleanNestCLIParseError.unknownFlag(command: "ports", flag: arg)
                    } else {
                        throw CleanNestCLIParseError.unexpectedArgument(command: "ports", argument: arg)
                    }
                }
                index += 1
            }
            return .ports(port: port, worktreesOnly: worktreesOnly, lanOnly: lanOnly, json: json)

        case "orphans":
            var json = false
            for arg in rest {
                switch arg {
                case "--json": json = true
                case "-h", "--help": return .help(topic: "orphans")
                default:
                    if arg.hasPrefix("-") {
                        throw CleanNestCLIParseError.unknownFlag(command: "orphans", flag: arg)
                    }
                    throw CleanNestCLIParseError.unexpectedArgument(command: "orphans", argument: arg)
                }
            }
            return .orphans(json: json)

        case "doctor":
            var json = false
            for arg in rest {
                switch arg {
                case "--json": json = true
                case "-h", "--help": return .help(topic: "doctor")
                default:
                    if arg.hasPrefix("-") {
                        throw CleanNestCLIParseError.unknownFlag(command: "doctor", flag: arg)
                    }
                    throw CleanNestCLIParseError.unexpectedArgument(command: "doctor", argument: arg)
                }
            }
            return .doctor(json: json)

        case "containers":
            var json = false
            for arg in rest {
                switch arg {
                case "--json": json = true
                case "-h", "--help": return .help(topic: "containers")
                default:
                    if arg.hasPrefix("-") {
                        throw CleanNestCLIParseError.unknownFlag(command: "containers", flag: arg)
                    }
                    throw CleanNestCLIParseError.unexpectedArgument(command: "containers", argument: arg)
                }
            }
            return .containers(json: json)

        case "advisor":
            var json = false
            var fast = false
            for arg in rest {
                switch arg {
                case "--json": json = true
                case "--fast": fast = true
                case "-h", "--help": return .help(topic: "advisor")
                default:
                    if arg.hasPrefix("-") {
                        throw CleanNestCLIParseError.unknownFlag(command: "advisor", flag: arg)
                    }
                    throw CleanNestCLIParseError.unexpectedArgument(command: "advisor", argument: arg)
                }
            }
            return .advisor(json: json, fast: fast)

        case "ade":
            var json = false
            for arg in rest {
                switch arg {
                case "--json": json = true
                case "-h", "--help": return .help(topic: "ade")
                default:
                    if arg.hasPrefix("-") {
                        throw CleanNestCLIParseError.unknownFlag(command: "ade", flag: arg)
                    }
                    throw CleanNestCLIParseError.unexpectedArgument(command: "ade", argument: arg)
                }
            }
            return .ade(json: json)

        case "scan":
            var dryRun = false
            var json = false
            for arg in rest {
                switch arg {
                case "--dry-run": dryRun = true
                case "--json": json = true
                case "-h", "--help": return .help(topic: "scan")
                default:
                    if arg.hasPrefix("-") {
                        throw CleanNestCLIParseError.unknownFlag(command: "scan", flag: arg)
                    }
                    throw CleanNestCLIParseError.unexpectedArgument(command: "scan", argument: arg)
                }
            }
            return .scan(dryRun: dryRun, json: json)

        default:
            throw CleanNestCLIParseError.unknownCommand(first)
        }
    }

    private static func parsePort(_ raw: String) throws -> Int {
        guard let value = Int(raw), (1...65_535).contains(value) else {
            throw CleanNestCLIParseError.invalidPort(raw)
        }
        return value
    }

    public static func helpText(topic: String? = nil) -> String {
        switch topic {
        case "status":
            return """
            Usage: cleannest status [--json]

            Print read-only Apple Silicon unified memory 5-bucket sandbox, CPU/thermal/fan telemetry,
            APFS real available storage, and active local model runtimes.
            """
        case "ports":
            return """
            Usage: cleannest ports [--port <N>] [--worktrees-only] [--lan-only] [--json]

            List current-user listening TCP ports with LAN exposure alerts, conflict groups,
            and reverse-attributed Git repositories / worktrees.
            """
        case "orphans":
            return """
            Usage: cleannest orphans [--json]

            Audit Agent hosts, MCP servers, workers, and headless browsers with fail-closed
            active-attached / managed-service / orphaned-candidate classification.
            Strictly read-only: never sends signals or terminates processes.
            """
        case "doctor":
            return """
            Usage: cleannest doctor [--json]

            Run read-only Mac Dev Doctor: battery & NVMe S.M.A.R.T. longevity, Mach-O / Rosetta 2
            architecture audit, LaunchAgents health, Xcode CLT, PATH order shadows, and broken symlinks.
            """
        case "containers":
            return """
            Usage: cleannest containers [--json]

            Audit container virtual disks (Docker Desktop, OrbStack, Colima, Lima) reconciling physical
            APFS block allocation vs sparse logical size, Docker daemon storage breakdown (with read-only
            volume protection), and Xcode CoreSimulator devices, runtimes, and shared caches.
            Strictly read-only: never prunes images, deletes simulators, or modifies files.
            """
        case "advisor":
            return """
            Usage: cleannest advisor [--json] [--fast]

            Generate a 7-dimension plain-language Space-Saving Advisor report across system/dev caches,
            hidden space traps (code_sign_clone, .turbo/.next, uninstalled App Support leftovers),
            container virtual disks, Xcode simulators, AI agent caches, and local LLM weights.
            --fast skips deep directory walks and returns a read-only volume summary from quick probes.
            Strictly read-only: never moves, modifies, or deletes any files.
            """
        case "ade":
            return """
            Usage: cleannest ade [--json]

            Audit ADE efficiency: always-loaded prompt bytes and approximate tokens per agent harness,
            oversized skill frontmatter and hard-copy skill drift, hourly-or-faster Orca automations
            without a --precheck gate, and local GitHub Actions workflows missing path filtering or
            concurrency cancellation.
            Strictly read-only: never edits prompts, skills, automations, or workflow files.
            """
        case "scan":
            return """
            Usage: cleannest scan [--dry-run] [--json]

            Show the latest cached cleanup preview or perform a bounded read-only dry-run scan.
            Strictly read-only: never moves, modifies, or deletes any files.
            """
        default:
            return """
            CleanNest CLI \(CleanNestVersion.current) (Build \(CleanNestVersion.build)) — strictly read-only Mac diagnostics

            USAGE:
              cleannest <command> [options]

            COMMANDS:
              status [--json]                                  Unified memory sandbox, sensors, APFS & local models
              ports [--port <N>] [--worktrees-only] [--json]   Listening TCP ports & Git worktree attribution
              orphans [--json]                                 Orphaned MCP & Agent process topology audit
              doctor [--json]                                  Rosetta 2, LaunchAgents, PATH & hardware longevity
              containers [--json]                              Container virtual disks & Xcode Simulator audit
              advisor [--json] [--fast]                        7-dimension plain-language Space-Saving Advisor
              ade [--json]                                     ADE prompt-context tax, automation precheck & CI waste
              scan [--dry-run] [--json]                        Read-only cleanup candidate summary
              version [--json]                                 Print CleanNest version and build number
              help                                             Show this help message

            SAFETY:
              Every command is 100% read-only. CleanNest CLI never deletes files, modifies settings,
              writes caches, or terminates processes.
            """
        }
    }
}

public struct CleanNestCLIStatusSnapshot: Sendable {
    public let capturedAt: Date
    public let monitor: NativeMonitorSample
    public let memorySandbox: UnifiedMemorySandboxSnapshot
    public let diskVolume: DiskVolumeSnapshot?
    public let localModels: LocalModelRuntimeSnapshot
    public let thermalSeries: ThermalSeriesSlice

    public init(
        capturedAt: Date = Date(),
        monitor: NativeMonitorSample,
        memorySandbox: UnifiedMemorySandboxSnapshot,
        diskVolume: DiskVolumeSnapshot?,
        localModels: LocalModelRuntimeSnapshot,
        thermalSeries: ThermalSeriesSlice = .empty
    ) {
        self.capturedAt = capturedAt
        self.monitor = monitor
        self.memorySandbox = memorySandbox
        self.diskVolume = diskVolume
        self.localModels = localModels
        self.thermalSeries = thermalSeries
    }
}

public struct CleanNestCLIScanResult: Sendable {
    public let source: String
    public let snapshot: CleanupPreviewSnapshot

    public init(source: String, snapshot: CleanupPreviewSnapshot) {
        self.source = source
        self.snapshot = snapshot
    }
}

public struct CleanNestCLIADEReport: Sendable {
    public let contextTax: ADEContextTaxReport
    public let automationPrecheck: AutomationPrecheckReport
    public let ciWorkflows: CIWorkflowAuditReport

    public init(
        contextTax: ADEContextTaxReport,
        automationPrecheck: AutomationPrecheckReport,
        ciWorkflows: CIWorkflowAuditReport
    ) {
        self.contextTax = contextTax
        self.automationPrecheck = automationPrecheck
        self.ciWorkflows = ciWorkflows
    }
}

public struct CleanNestCLIRunner: Sendable {
    public typealias StatusProvider = @Sendable () async -> CleanNestCLIStatusSnapshot
    public typealias PortsProvider = @Sendable () async -> LocalPortRadarSnapshot
    public typealias OrphansProvider = @Sendable () async -> AgentProcessTopologySnapshot
    public typealias DoctorProvider = @Sendable () async -> MacDevDoctorReport
    public typealias ContainersProvider = @Sendable () async -> ContainerSimulatorSnapshot
    public typealias AdvisorProvider = @Sendable (_ fast: Bool) async -> SpaceSavingAdvisorReport
    public typealias ADEProvider = @Sendable () async -> CleanNestCLIADEReport
    public typealias ScanProvider = @Sendable (_ dryRun: Bool) async -> CleanNestCLIScanResult

    private let homeDirectory: URL
    private let statusProvider: StatusProvider
    private let portsProvider: PortsProvider
    private let orphansProvider: OrphansProvider
    private let doctorProvider: DoctorProvider
    private let containersProvider: ContainersProvider
    private let advisorProvider: AdvisorProvider
    private let adeProvider: ADEProvider
    private let scanProvider: ScanProvider

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        statusProvider: StatusProvider? = nil,
        portsProvider: PortsProvider? = nil,
        orphansProvider: OrphansProvider? = nil,
        doctorProvider: DoctorProvider? = nil,
        containersProvider: ContainersProvider? = nil,
        advisorProvider: AdvisorProvider? = nil,
        adeProvider: ADEProvider? = nil,
        scanProvider: ScanProvider? = nil,
        cleanupPreviewURL: URL = CleanNestDataPaths.cleanupPreviewSnapshot(),
        systemDataURL: URL = CleanNestDataPaths.systemDataSnapshot()
    ) {
        let standardizedHome = homeDirectory.standardizedFileURL
        let standardizedPreviewURL = cleanupPreviewURL.standardizedFileURL
        let standardizedSystemDataURL = systemDataURL.standardizedFileURL
        self.homeDirectory = standardizedHome
        self.statusProvider = statusProvider ?? {
            await Self.captureLiveStatus()
        }
        self.portsProvider = portsProvider ?? {
            await LocalPortRadarScanner(homeDirectory: standardizedHome).scanAsync(currentUserOnly: true)
        }
        self.orphansProvider = orphansProvider ?? {
            await AgentProcessTopologyScanner(homeDirectory: standardizedHome.path).scan()
        }
        self.doctorProvider = doctorProvider ?? {
            await MacDevDoctorScanner(
                configuration: MacDevDoctorScanner.Configuration(homeDirectory: standardizedHome)
            ).scan()
        }
        self.containersProvider = containersProvider ?? {
            await ContainerSimulatorAuditor(homeDirectory: standardizedHome).audit()
        }
        self.advisorProvider = advisorProvider ?? { fast in
            await Self.captureLiveAdvisor(
                homeDirectory: standardizedHome,
                systemDataURL: standardizedSystemDataURL,
                fast: fast
            )
        }
        self.adeProvider = adeProvider ?? {
            await Self.captureLiveADE(homeDirectory: standardizedHome)
        }
        self.scanProvider = scanProvider ?? { dryRun in
            await Self.captureLiveScan(
                dryRun: dryRun,
                homeDirectory: standardizedHome,
                cleanupPreviewURL: standardizedPreviewURL
            )
        }
    }

    public static func live() -> CleanNestCLIRunner {
        CleanNestCLIRunner()
    }

    public func run(arguments: [String]) async -> CleanNestCLIResult {
        let command: CleanNestCLICommand
        do {
            command = try CleanNestCLIParser.parse(arguments)
        } catch {
            return CleanNestCLIResult(
                exitCode: 64,
                stdout: "",
                stderr: "error: \(error.localizedDescription)\n"
            )
        }

        switch command {
        case .help(let topic):
            return CleanNestCLIResult(
                exitCode: 0,
                stdout: CleanNestCLIParser.helpText(topic: topic) + "\n"
            )

        case .version(let json):
            if json {
                let payload: JSONValue = .object([
                    "product": .string("CleanNest"),
                    "version": .string(CleanNestVersion.current),
                    "build": .string(CleanNestVersion.build),
                    "read_only": .bool(true)
                ])
                return jsonResult(payload)
            }
            return CleanNestCLIResult(
                exitCode: 0,
                stdout: "CleanNest \(CleanNestVersion.current) (Build \(CleanNestVersion.build))\n"
            )

        case .status(let json):
            let snapshot = await statusProvider()
            if json {
                return jsonResult(statusJSON(snapshot))
            }
            return CleanNestCLIResult(exitCode: 0, stdout: renderStatusHuman(snapshot))

        case .ports(let portFilter, let worktreesOnly, let lanOnly, let json):
            let raw = await portsProvider()
            let snapshot = raw.redactedForExternalExport(homeDirectory: homeDirectory)
            let filtered = snapshot.entries.filter { entry in
                if let portFilter, entry.port != portFilter { return false }
                if worktreesOnly, !entry.isGitWorktree { return false }
                if lanOnly, !entry.isExposedToLAN { return false }
                return true
            }
            let conflicts = snapshot.conflictGroups.filter { group in
                if let portFilter, group.port != portFilter { return false }
                return true
            }
            if json {
                return jsonResult(
                    portsJSON(
                        snapshot: snapshot,
                        entries: filtered,
                        conflicts: conflicts,
                        portFilter: portFilter,
                        worktreesOnly: worktreesOnly,
                        lanOnly: lanOnly
                    )
                )
            }
            return CleanNestCLIResult(
                exitCode: 0,
                stdout: renderPortsHuman(snapshot: snapshot, entries: filtered, conflicts: conflicts)
            )

        case .orphans(let json):
            let snapshot = await orphansProvider()
            if json {
                return jsonResult(orphansJSON(snapshot))
            }
            return CleanNestCLIResult(exitCode: 0, stdout: renderOrphansHuman(snapshot))

        case .doctor(let json):
            let report = await doctorProvider()
            if json {
                return jsonResult(doctorJSON(report))
            }
            return CleanNestCLIResult(exitCode: 0, stdout: renderDoctorHuman(report))

        case .containers(let json):
            let raw = await containersProvider()
            let snapshot = raw.redactedForExternalExport(homeDirectory: homeDirectory)
            if json {
                return jsonResult(containersJSON(snapshot))
            }
            return CleanNestCLIResult(exitCode: 0, stdout: renderContainersHuman(snapshot))

        case .advisor(let json, let fast):
            let report = await advisorProvider(fast)
            if json {
                return jsonResult(advisorJSON(report))
            }
            return CleanNestCLIResult(exitCode: 0, stdout: renderAdvisorHuman(report))

        case .ade(let json):
            let report = await adeProvider()
            if json {
                return jsonResult(adeJSON(report))
            }
            return CleanNestCLIResult(exitCode: 0, stdout: renderADEHuman(report))

        case .scan(let dryRun, let json):
            let scan = await scanProvider(dryRun)
            if json {
                return jsonResult(scanJSON(scan, dryRun: dryRun))
            }
            return CleanNestCLIResult(exitCode: 0, stdout: renderScanHuman(scan))
        }
    }

    // MARK: - Live Data Capture (Read-Only, Off MainActor)

    private static func captureLiveStatus() async -> CleanNestCLIStatusSnapshot {
        let monitor = NativeSystemMonitor()
        let config = MenuBarMonitorConfiguration.defaults

        async let localModelsTask = LocalModelRuntimeDiscovery().discover()
        async let diskTask = Task.detached(priority: .utility) {
            DiskVolumeSnapshot.capture(for: URL(fileURLWithPath: "/", isDirectory: true))
        }.value

        await monitor.setClusterFrequencySamplingEnabled(true)
        // Prime CPU ticks and cluster residency before taking the second sample.
        _ = await monitor.sample(configuration: config)
        try? await Task.sleep(for: .milliseconds(120))
        async let monitorTask = monitor.sample(configuration: config)

        let localModels = await localModelsTask
        let modelPIDs = Set(localModels.instances.compactMap { $0.process?.pid })
        let sandbox = await Task.detached(priority: .utility) {
            UnifiedMemorySandboxCalculator.sample(localModelPIDs: modelPIDs)
        }.value
        let monitorSample = await monitorTask
        let diskVolume = await diskTask
        let thermalSeries = await monitor.thermalSeries(window: .tenMinutes, now: monitorSample.sampledAt)

        return CleanNestCLIStatusSnapshot(
            capturedAt: Date(),
            monitor: monitorSample,
            memorySandbox: sandbox,
            diskVolume: diskVolume,
            localModels: localModels,
            thermalSeries: thermalSeries
        )
    }

    private static func captureLiveScan(
        dryRun: Bool,
        homeDirectory: URL,
        cleanupPreviewURL: URL
    ) async -> CleanNestCLIScanResult {
        if !dryRun,
           let cached = try? CleanupPreviewPersistence.load(from: cleanupPreviewURL) {
            return CleanNestCLIScanResult(
                source: "persisted_preview_snapshot",
                snapshot: cached
            )
        }
        let candidates = await Task.detached(priority: .utility) {
            await CleanupScanner(homeDirectory: homeDirectory).scan(includeApplicationCaches: false)
        }.value
        let preview = CleanupPreviewSnapshot.make(
            candidates: candidates,
            homeDirectory: homeDirectory,
            limit: 64
        )
        return CleanNestCLIScanResult(
            source: "live_bounded_dry_run",
            snapshot: preview
        )
    }

    /// Optional overrides for non-model host-wide scanners invoked by `captureLiveAdvisor`.
    /// Production callers use `.live` (all `nil`), keeping default scanners unchanged while
    /// allowing tests to isolate live local-model wiring from unrelated host filesystem scans.
    public struct LiveAdvisorHostScannerOverrides: Sendable {
        public let volumeProvider: (@Sendable () async -> DiskVolumeSnapshot?)?
        public let cleanupProvider: (@Sendable (URL) async -> [CleanupCandidate])?
        public let containerProvider: (@Sendable (URL) async -> ContainerSimulatorSnapshot?)?
        public let nativeToolsProvider: (@Sendable () async -> NativeDeveloperStorageSnapshot?)?
        public let agentProvider: (@Sendable (URL) async -> AgentWorkspaceSnapshot?)?
        public let applicationsProvider: (@Sendable () async -> [InstalledApplication])?
        public let systemDataProvider: (@Sendable (URL, URL) async -> SystemDataReport?)?
        public let hiddenTrapsProvider: (@Sendable (URL) async -> HiddenSpaceTrapSnapshot?)?

        public init(
            volumeProvider: (@Sendable () async -> DiskVolumeSnapshot?)? = nil,
            cleanupProvider: (@Sendable (URL) async -> [CleanupCandidate])? = nil,
            containerProvider: (@Sendable (URL) async -> ContainerSimulatorSnapshot?)? = nil,
            nativeToolsProvider: (@Sendable () async -> NativeDeveloperStorageSnapshot?)? = nil,
            agentProvider: (@Sendable (URL) async -> AgentWorkspaceSnapshot?)? = nil,
            applicationsProvider: (@Sendable () async -> [InstalledApplication])? = nil,
            systemDataProvider: (@Sendable (URL, URL) async -> SystemDataReport?)? = nil,
            hiddenTrapsProvider: (@Sendable (URL) async -> HiddenSpaceTrapSnapshot?)? = nil
        ) {
            self.volumeProvider = volumeProvider
            self.cleanupProvider = cleanupProvider
            self.containerProvider = containerProvider
            self.nativeToolsProvider = nativeToolsProvider
            self.agentProvider = agentProvider
            self.applicationsProvider = applicationsProvider
            self.systemDataProvider = systemDataProvider
            self.hiddenTrapsProvider = hiddenTrapsProvider
        }

        public static let live = LiveAdvisorHostScannerOverrides()

        public static let emptyHostScans = LiveAdvisorHostScannerOverrides(
            volumeProvider: { nil },
            cleanupProvider: { _ in [] },
            containerProvider: { _ in nil },
            nativeToolsProvider: { nil },
            agentProvider: { _ in nil },
            applicationsProvider: { [] },
            systemDataProvider: { _, _ in nil },
            hiddenTrapsProvider: { _ in nil }
        )
    }

    public static func captureLiveAdvisor(
        homeDirectory: URL,
        systemDataURL: URL = CleanNestDataPaths.systemDataSnapshot(),
        runtimeDiscoveryProvider: (@Sendable () async -> LocalModelRuntimeSnapshot)? = nil,
        hostScannerOverrides: LiveAdvisorHostScannerOverrides = .live,
        fast: Bool = false
    ) async -> SpaceSavingAdvisorReport {
        if fast {
            let volume: DiskVolumeSnapshot?
            if let volumeProvider = hostScannerOverrides.volumeProvider {
                volume = await volumeProvider()
            } else {
                volume = await Task.detached(priority: .utility) {
                    DiskVolumeSnapshot.capture(for: URL(fileURLWithPath: "/", isDirectory: true))
                }.value
            }
            return SpaceSavingAdvisor.evaluate(
                volume: volume,
                cleanupCandidates: [],
                containerSnapshot: nil,
                nativeTools: nil,
                agentSnapshot: nil,
                modelLedger: nil,
                applications: [],
                systemData: nil,
                diskReport: nil,
                hiddenTraps: nil,
                activeLocalModelRuntimeSnapshot: nil,
                homeDirectory: homeDirectory.standardizedFileURL,
                isFastSummary: true
            )
        }
        let stdHome = homeDirectory.standardizedFileURL
        async let volumeTask: DiskVolumeSnapshot? = {
            if let provider = hostScannerOverrides.volumeProvider {
                return await provider()
            }
            return await Task.detached(priority: .utility) {
                DiskVolumeSnapshot.capture(for: URL(fileURLWithPath: "/", isDirectory: true))
            }.value
        }()
        async let cleanupTask: [CleanupCandidate] = {
            if let provider = hostScannerOverrides.cleanupProvider {
                return await provider(stdHome)
            }
            return await Task.detached(priority: .utility) {
                await CleanupScanner(homeDirectory: stdHome).scan(includeApplicationCaches: false)
            }.value
        }()
        async let containersTask: ContainerSimulatorSnapshot? = {
            if let provider = hostScannerOverrides.containerProvider {
                return await provider(stdHome)
            }
            return await ContainerSimulatorAuditor(homeDirectory: stdHome).audit()
        }()
        async let nativeToolsTask: NativeDeveloperStorageSnapshot? = {
            if let provider = hostScannerOverrides.nativeToolsProvider {
                return await provider()
            }
            return await NativeDeveloperStorageInspector().inspect()
        }()
        async let agentTask: AgentWorkspaceSnapshot? = {
            if let provider = hostScannerOverrides.agentProvider {
                return await provider(stdHome)
            }
            return (try? await AgentWorkspaceScanner().scan(homeDirectory: stdHome))?.snapshot
        }()
        async let runtimeSnapshotTask: LocalModelRuntimeSnapshot = {
            if let runtimeDiscoveryProvider {
                return await runtimeDiscoveryProvider()
            }
            return await LocalModelRuntimeDiscovery().discover()
        }()
        async let appsTask: [InstalledApplication] = {
            if let provider = hostScannerOverrides.applicationsProvider {
                return await provider()
            }
            return await ApplicationScanner().scan()
        }()
        async let systemDataTask: SystemDataReport? = {
            if let provider = hostScannerOverrides.systemDataProvider {
                return await provider(stdHome, systemDataURL)
            }
            if let persisted = try? SystemDataReportPersistence.load(from: systemDataURL, homeDirectory: stdHome) {
                return persisted
            }
            return try? await SystemDataScanner(maximumEntriesPerLocation: 25_000).scan(
                homeDirectory: stdHome,
                protectedAccessConfirmed: false
            )
        }()
        async let trapsTask: HiddenSpaceTrapSnapshot? = {
            if let provider = hostScannerOverrides.hiddenTrapsProvider {
                return await provider(stdHome)
            }
            return await Task.detached(priority: .utility) {
                let config = HiddenSpaceTrapScanner.Configuration(
                    homeDirectory: stdHome,
                    hasFullDiskAccess: false
                )
                return HiddenSpaceTrapScanner(configuration: config).scan()
            }.value
        }()

        let runtimeSnapshot = await runtimeSnapshotTask
        async let modelsTask = Task.detached(priority: .utility) {
            LocalModelStorageInspector().inspect(
                homeDirectory: stdHome,
                runtimeSnapshot: runtimeSnapshot
            )
        }.value

        let volume = await volumeTask
        let cleanupCandidates = await cleanupTask
        let containerSnapshot = await containersTask
        let nativeTools = await nativeToolsTask
        let agentSnapshot = await agentTask
        let modelLedger = await modelsTask
        let applications = await appsTask
        let systemData = await systemDataTask
        let hiddenTraps = await trapsTask

        return SpaceSavingAdvisor.evaluate(
            volume: volume,
            cleanupCandidates: cleanupCandidates,
            containerSnapshot: containerSnapshot,
            nativeTools: nativeTools,
            agentSnapshot: agentSnapshot,
            modelLedger: modelLedger,
            applications: applications,
            systemData: systemData,
            diskReport: nil,
            hiddenTraps: hiddenTraps,
            activeLocalModelRuntimeSnapshot: runtimeSnapshot,
            homeDirectory: stdHome
        )
    }

    public static func captureLiveADE(homeDirectory: URL) async -> CleanNestCLIADEReport {
        let stdHome = homeDirectory.standardizedFileURL
        async let contextTaxTask = ADEContextTaxScanner(homeDirectory: stdHome).scan()
        async let automationTask = AutomationPrecheckAdvisor().audit()
        // Authorized workspace roots are stored only in the main CleanNest app's UserDefaults.standard
        // domain (AppStore.swift:485,563; AppStore+Cleanup.swift:451), so standalone CLI/MCP binaries
        // pass no workspace roots and report `no_authorized_workspace` without creating new persistence.
        async let ciWorkflowsTask = CIWorkflowAuditor(workspaceRoots: []).audit()
        return CleanNestCLIADEReport(
            contextTax: await contextTaxTask,
            automationPrecheck: await automationTask,
            ciWorkflows: await ciWorkflowsTask
        )
    }

    // MARK: - JSON Builders (Redacted & Deterministic)

    private func statusJSON(_ status: CleanNestCLIStatusSnapshot) -> JSONValue {
        let sandbox = status.memorySandbox
        let monitor = status.monitor
        let apfsValue: JSONValue
        if let volume = status.diskVolume {
            apfsValue = .object([
                "volume_name": .string(volume.volumeName),
                "total_bytes": .number(Double(volume.totalBytes)),
                "available_bytes": .number(Double(volume.availableBytes)),
                "used_bytes": .number(Double(volume.usedBytes)),
                "available_for_important_usage_bytes": volume.availableForImportantUsageBytes.map { .number(Double($0)) } ?? .null,
                "purgeable_delta_bytes": volume.reclaimableCapacityBytes.map { .number(Double($0)) } ?? .null
            ])
        } else {
            apfsValue = .object([
                "volume_name": .null,
                "total_bytes": .null,
                "available_bytes": monitor.diskFreeBytes.map { .number(Double($0)) } ?? .null,
                "used_bytes": .null,
                "available_for_important_usage_bytes": .null,
                "purgeable_delta_bytes": .null
            ])
        }

        let runningInstances = status.localModels.instances.filter {
            $0.phase == .runningHealthy || $0.phase == .runningUnverified
        }

        return .object([
            "schema_version": .number(1),
            "version": .string(CleanNestVersion.current),
            "build": .string(CleanNestVersion.build),
            "captured_at": .string(Self.iso8601(status.capturedAt)),
            "read_only": .bool(true),
            "system": .object([
                "cpu_usage_percent": monitor.cpuUsage.map(JSONValue.number) ?? .null,
                "temperature_celsius": monitor.temperatureCelsius.map(JSONValue.number) ?? .null,
                "thermal_state": .string(monitor.thermalState.rawValue),
                "fan_rpm": monitor.fanRPM.map(JSONValue.number) ?? .null,
                "fan_count": monitor.fanCount.map { .number(Double($0)) } ?? .null,
                "memory_pressure": .string(sandbox.pressureLevel.rawValue),
                "battery_level_percent": monitor.batteryLevel.map(JSONValue.number) ?? .null
            ]),
            "apfs": apfsValue,
            "memory_sandbox": .object([
                "total_physical_bytes": .number(Double(sandbox.totalPhysicalBytes)),
                "total_used_bytes": .number(Double(sandbox.totalUsedBytes)),
                "used_percent": .number(sandbox.usedPercent),
                "wired_bytes": .number(Double(sandbox.wiredBytes)),
                "compressed_bytes": .number(Double(sandbox.compressedBytes)),
                "swap_used_bytes": .number(Double(sandbox.swapUsedBytes)),
                "swap_total_bytes": .number(Double(sandbox.swapTotalBytes)),
                "safety_reserve_bytes": .number(Double(sandbox.safetyReserveBytes)),
                "safe_model_headroom_bytes": .number(Double(sandbox.safeModelHeadroomBytes)),
                "headroom_if_models_unloaded_bytes": .number(Double(sandbox.headroomIfModelsUnloadedBytes)),
                "highest_comfortable_tier": sandbox.highestComfortableTier.map { .string($0.rawValue) } ?? .null,
                "highest_comfortable_tier_if_unloaded": sandbox.highestComfortableTierIfUnloaded.map { .string($0.rawValue) } ?? .null,
                "buckets": .array(sandbox.buckets.map { bucket in
                    .object([
                        "kind": .string(bucket.kind.rawValue),
                        "display_name": .string(bucket.kind.displayName),
                        "bytes": .number(Double(bucket.bytes)),
                        "share_of_total": .number(bucket.shareOfTotal),
                        "process_count": .number(Double(bucket.processCount))
                    ])
                }),
                "model_fit_assessments": .array(sandbox.modelFitAssessments.map { item in
                    .object([
                        "tier": .string(item.tier.rawValue),
                        "display_name": .string(item.tier.displayName),
                        "required_bytes": .number(Double(item.requiredBytes)),
                        "current_verdict": .string(item.currentVerdict.rawValue),
                        "verdict_if_models_unloaded": .string(item.verdictIfModelsUnloaded.rawValue)
                    ])
                })
            ]),
            "power_telemetry": monitor.powerFlow.jsonValue,
            "cpu_cluster_frequencies": monitor.clusterFrequencies?.jsonValue ?? .null,
            "thermal_throttle_attribution": ThermalThrottleAttribution.make(
                thermalState: monitor.thermalState,
                activeLocalInferenceCount: runningInstances.count
            ).jsonValue,
            "thermal_series": status.thermalSeries.jsonValue,
            "local_models": .object([
                "phase": .string(status.localModels.phase.rawValue),
                "running_count": .number(Double(runningInstances.count)),
                "instances": .array(runningInstances.map { instance in
                    .object([
                        "platform": .string(instance.platform.rawValue),
                        "phase": .string(instance.phase.rawValue),
                        "exposure": .string(instance.exposure.rawValue),
                        "default_model_id": instance.defaultModelID.map { .string(redact($0)) } ?? .null,
                        "model_ids": .array(instance.modelIDs.map { .string(redact($0)) }),
                        "pid": instance.process.map { .number(Double($0.pid)) } ?? .null,
                        "supervisor_label": instance.supervisor.map { .string($0.label) } ?? .null,
                        "supervisor_disabled": instance.supervisor.map { .bool($0.isDisabled) } ?? .null,
                        "evidence": .array(instance.evidence.map { .string($0.rawValue) })
                    ])
                })
            ])
        ])
    }

    private func portsJSON(
        snapshot: LocalPortRadarSnapshot,
        entries: [ListeningPortEntry],
        conflicts: [PortConflictGroup],
        portFilter: Int?,
        worktreesOnly: Bool,
        lanOnly: Bool
    ) -> JSONValue {
        .object([
            "schema_version": .number(1),
            "captured_at": .string(Self.iso8601(snapshot.capturedAt)),
            "read_only": .bool(true),
            "filters": .object([
                "port": portFilter.map { .number(Double($0)) } ?? .null,
                "worktrees_only": .bool(worktreesOnly),
                "lan_only": .bool(lanOnly)
            ]),
            "inspected_process_count": .number(Double(snapshot.inspectedProcessCount)),
            "total_count": .number(Double(entries.count)),
            "unique_port_count": .number(Double(Set(entries.map(\.port)).count)),
            "lan_exposed_count": .number(Double(entries.filter(\.isExposedToLAN).count)),
            "git_worktree_count": .number(Double(entries.filter(\.isGitWorktree).count)),
            "conflict_count": .number(Double(conflicts.count)),
            "diagnostic": .string(redact(snapshot.diagnostic)),
            "entries": .array(entries.map { entry in
                let scope: String
                switch entry.bindingScope {
                case .loopback: scope = "loopback"
                case .allInterfaces: scope = "all_interfaces"
                case .specificInterface: scope = "specific_interface"
                }
                let gitValue: JSONValue
                if let git = entry.gitAttribution {
                    gitValue = .object([
                        "repo_name": .string(git.repoName),
                        "branch": git.displayBranchLabel.map(JSONValue.string) ?? .null,
                        "is_worktree": .bool(git.isWorktree),
                        "worktree_name": git.worktreeName.map(JSONValue.string) ?? .null,
                        "root_path": .string(redact(git.redactedRootPath)),
                        "agent_hint": git.agentHint.map(JSONValue.string) ?? .null
                    ])
                } else {
                    gitValue = .null
                }
                return .object([
                    "port": .number(Double(entry.port)),
                    "bind_address": .string(entry.bindAddress),
                    "address_family": .string(entry.addressFamily.rawValue),
                    "binding_scope": .string(scope),
                    "is_exposed_to_lan": .bool(entry.isExposedToLAN),
                    "is_common_dev_port": .bool(entry.isCommonDevPort),
                    "service_hint": entry.serviceHint.map(JSONValue.string) ?? .null,
                    "loopback_url": entry.loopbackURLString.map(JSONValue.string) ?? .null,
                    "pid": .number(Double(entry.pid)),
                    "process_name": .string(entry.processName),
                    "executable_path": entry.redactedExecutablePath.map { .string(redact($0)) } ?? .null,
                    "working_directory": entry.redactedWorkingDirectory.map { .string(redact($0)) } ?? .null,
                    "git_attribution": gitValue
                ])
            }),
            "conflicts": .array(conflicts.map { group in
                .object([
                    "port": .number(Double(group.port)),
                    "process_count": .number(Double(group.processCount)),
                    "pids": .array(group.distinctProcessIDs.map { .number(Double($0)) }),
                    "involves_multiple_worktrees": .bool(group.involvesMultipleWorktrees),
                    "has_mixed_exposure": .bool(group.hasMixedExposure),
                    "summary": .string(group.summary)
                ])
            })
        ])
    }

    private func orphansJSON(_ snapshot: AgentProcessTopologySnapshot) -> JSONValue {
        func nodeJSON(_ node: AgentProcessNode) -> JSONValue {
            .object([
                "pid": .number(Double(node.pid)),
                "parent_pid": .number(Double(node.parentPID)),
                "name": .string(redact(node.name)),
                "display_name": .string(redact(node.displayName)),
                "role": .string(node.role.rawValue),
                "disposition": .string(node.disposition.rawValue),
                "matched_signature": .string(redact(node.matchedSignature)),
                "package_hint": node.packageHint.map { .string(redact($0)) } ?? .null,
                "redacted_command_summary": .string(redact(node.redactedCommandSummary)),
                "executable_path": node.executablePath.map { .string(redact($0)) } ?? .null,
                "physical_footprint_bytes": .number(Double(node.physicalFootprintBytes)),
                "cpu_percent": node.cpuPercent.map(JSONValue.number) ?? .null,
                "age_seconds": .number(node.ageSeconds),
                "is_reapable_orphan": .bool(node.isReapableOrphan),
                "anchor_host_pid": node.anchorHostPID.map { .number(Double($0)) } ?? .null,
                "anchor_host_name": node.anchorHostName.map { .string(redact($0)) } ?? .null,
                "launch_agent_label": node.launchAgentLabel.map(JSONValue.string) ?? .null,
                "reason": .string(redact(node.reason))
            ])
        }

        return .object([
            "schema_version": .number(1),
            "captured_at": .string(Self.iso8601(snapshot.capturedAt)),
            "read_only": .bool(true),
            "total_scanned_processes": .number(Double(snapshot.totalScannedProcessCount)),
            "orphan_count": .number(Double(snapshot.orphanCount)),
            "reclaimable_orphan_bytes": .number(Double(snapshot.reclaimableOrphanBytes)),
            "active_attached_count": .number(Double(snapshot.activeAttachedNodes.count)),
            "managed_service_count": .number(Double(snapshot.managedServiceNodes.count)),
            "launch_agent_query_succeeded": .bool(snapshot.launchAgentQuerySucceeded),
            "diagnostic": .string(redact(snapshot.diagnostic)),
            "orphans": .array(snapshot.orphanedCandidates.map(nodeJSON)),
            "active_attached": .array(snapshot.activeAttachedNodes.map(nodeJSON)),
            "managed_services": .array(snapshot.managedServiceNodes.map(nodeJSON))
        ])
    }

    private func doctorJSON(_ report: MacDevDoctorReport) -> JSONValue {
        let battery = report.hardwareLongevity.battery
        let storage = report.hardwareLongevity.storage
        let arch = report.architectureAudit
        let toolchain = report.toolchainHealth

        return .object([
            "schema_version": .number(1),
            "captured_at": .string(Self.iso8601(report.capturedAt)),
            "read_only": .bool(true),
            "health_score": .number(Double(report.healthScore)),
            "recommendations": .array(report.recommendations.map { .string(redact($0)) }),
            "hardware_longevity": .object([
                "battery": .object([
                    "availability": .string(battery.availability.rawValue),
                    "cycle_count": battery.cycleCount.map { .number(Double($0)) } ?? .null,
                    "design_capacity_mah": battery.designCapacityMAh.map { .number(Double($0)) } ?? .null,
                    "max_capacity_mah": battery.maxCapacityMAh.map { .number(Double($0)) } ?? .null,
                    "health_percent": battery.healthPercent.map(JSONValue.number) ?? .null,
                    "power_watts": battery.powerWatts.map(JSONValue.number) ?? .null,
                    "is_external_connected": battery.isExternalConnected.map(JSONValue.bool) ?? .null,
                    "is_charging": battery.isCharging.map(JSONValue.bool) ?? .null,
                    "temperature_celsius": battery.temperatureCelsius.map(JSONValue.number) ?? .null,
                    "source_detail": .string(battery.sourceDetail)
                ]),
                "storage": .object([
                    "status": .string(storage.status.rawValue),
                    "media_name": storage.mediaName.map(JSONValue.string) ?? .null,
                    "percentage_used": storage.percentageUsed.map { .number(Double($0)) } ?? .null,
                    "data_read_bytes": storage.dataReadBytes.map { .number(Double($0)) } ?? .null,
                    "data_written_bytes": storage.dataWrittenBytes.map { .number(Double($0)) } ?? .null,
                    "source_detail": .string(storage.sourceDetail)
                ])
            ]),
            "architecture_audit": .object([
                "host_is_apple_silicon": .bool(arch.hostIsAppleSilicon),
                "scanned_application_count": .number(Double(arch.scannedApplicationCount)),
                "scanned_cli_binary_count": .number(Double(arch.scannedCLIBinaryCount)),
                "apple_silicon_native_count": .number(Double(arch.appleSiliconNativeCount)),
                "universal2_count": .number(Double(arch.universal2Count)),
                "intel_only_app_count": .number(Double(arch.intelOnlyApps.count)),
                "intel_only_cli_count": .number(Double(arch.intelOnlyCLIBinaries.count)),
                "running_rosetta_count": .number(Double(arch.runningRosettaProcesses.count)),
                "user_rosetta_count": .number(Double(arch.thirdPartyRosettaProcesses.count)),
                "system_builtin_rosetta_count": .number(Double(arch.systemBuiltinRosettaProcesses.count)),
                "cli_binary_scan_truncated": .bool(arch.cliBinaryScanTruncated),
                "intel_only_apps": .array(arch.intelOnlyApps.map { item in
                    .object([
                        "name": .string(item.name),
                        "path": .string(redact(item.path)),
                        "bundle_identifier": item.bundleIdentifier.map(JSONValue.string) ?? .null,
                        "architecture": .string(item.architecture.rawValue)
                    ])
                }),
                "intel_only_cli_binaries": .array(arch.intelOnlyCLIBinaries.map { item in
                    .object([
                        "name": .string(item.name),
                        "path": .string(redact(item.path)),
                        "architecture": .string(item.architecture.rawValue)
                    ])
                }),
                "running_rosetta_processes": .array(arch.runningRosettaProcesses.map { proc in
                    .object([
                        "pid": .number(Double(proc.pid)),
                        "name": .string(proc.name),
                        "executable_path": proc.executablePath.map { .string(redact($0)) } ?? .null,
                        "is_system_builtin": .bool(proc.isSystemBuiltinTranslation)
                    ])
                })
            ]),
            "launch_agents": .object([
                "total_count": .number(Double(report.launchAgents.count)),
                "orphaned_user_count": .number(Double(report.orphanedUserLaunchAgents.count)),
                "orphaned_system_count": .number(Double(report.orphanedSystemLaunchAgents.count)),
                "invalid_count": .number(Double(report.invalidLaunchAgents.count)),
                "entries": .array(report.launchAgents.map { entry in
                    .object([
                        "label": .string(entry.label),
                        "plist_path": .string(redact(entry.plistPath)),
                        "scope": .string(entry.scope.rawValue),
                        "status": .string(entry.status.rawValue),
                        "program_path": entry.programPath.map { .string(redact($0)) } ?? .null,
                        "program_exists": .bool(entry.programExists),
                        "run_at_load": .bool(entry.runAtLoad),
                        "keep_alive": .bool(entry.keepAlive),
                        "signing_team_id": entry.signingTeamID.map(JSONValue.string) ?? .null,
                        "detail": .string(redact(entry.detail))
                    ])
                })
            ]),
            "launch_agent_deep_audit": launchAgentDeepAuditJSON(report.launchAgentDeepAudit),
            "toolchain_health": .object([
                "is_xcode_clt_installed": .bool(toolchain.isXcodeCLTInstalled),
                "xcode_clt_path": toolchain.xcodeCLTPath.map { .string(redact($0)) } ?? .null,
                "has_apple_silicon_path_order_conflict": .bool(toolchain.hasAppleSiliconPathOrderConflict),
                "path_order_detail": toolchain.pathOrderDetail.map { .string(redact($0)) } ?? .null,
                "issue_count": .number(Double(toolchain.issueCount)),
                "command_shadows": .array(toolchain.commandShadows.map { shadow in
                    .object([
                        "command": .string(shadow.command),
                        "active_path": .string(redact(shadow.activePath)),
                        "shadowed_paths": .array(shadow.shadowedPaths.map { .string(redact($0)) }),
                        "is_suspicious_order": .bool(shadow.isSuspiciousOrder),
                        "detail": .string(redact(shadow.detail))
                    ])
                }),
                "broken_symlinks": .array(toolchain.brokenSymlinks.map { broken in
                    .object([
                        "directory": .string(redact(broken.directory)),
                        "symlink_path": .string(redact(broken.symlinkPath)),
                        "target_path": .string(redact(broken.targetPath)),
                        "reason": .string(redact(broken.reason))
                    ])
                })
            ])
        ])
    }

    private func containersJSON(_ snapshot: ContainerSimulatorSnapshot) -> JSONValue {
        let sim = snapshot.simulator
        let docker = snapshot.dockerDaemon
        return .object([
            "schema_version": .number(1),
            "captured_at": .string(Self.iso8601(snapshot.capturedAt)),
            "read_only": .bool(true),
            "total_virtual_disk_allocated_bytes": .number(Double(snapshot.totalVirtualDiskAllocatedBytes)),
            "total_virtual_disk_logical_bytes": .number(Double(snapshot.totalVirtualDiskLogicalBytes)),
            "total_safe_reclaimable_bytes": .number(Double(snapshot.totalSafeReclaimableBytes)),
            "virtual_disks": .array(snapshot.virtualDisks.map { disk in
                .object([
                    "engine": .string(disk.engine.rawValue),
                    "display_name": .string(disk.engine.displayName),
                    "path": .string(redact(disk.path)),
                    "exists": .bool(disk.exists),
                    "allocated_bytes": .number(Double(disk.allocatedBytes)),
                    "logical_bytes": .number(Double(disk.logicalBytes)),
                    "sparse_overhead_bytes": .number(Double(disk.sparseOverheadBytes)),
                    "file_count": .number(Double(disk.fileCount))
                ])
            }),
            "docker_daemon": .object([
                "status": .string(docker.status.rawValue),
                "executable_path": docker.executablePath.map { .string(redact($0)) } ?? .null,
                "running_container_count": .number(Double(docker.runningContainerCount)),
                "dangling_image_count": .number(Double(docker.danglingImageCount)),
                "dangling_image_bytes": .number(Double(docker.danglingImageBytes)),
                "build_cache_reclaimable_bytes": .number(Double(docker.buildCacheReclaimableBytes)),
                "diagnostic": .string(redact(docker.diagnostic)),
                "categories": .array(docker.categories.map { cat in
                    .object([
                        "kind": .string(cat.kind),
                        "total_count": .number(Double(cat.totalCount)),
                        "active_count": .number(Double(cat.activeCount)),
                        "size_text": .string(cat.sizeText),
                        "reclaimable_text": .string(cat.reclaimableText),
                        "estimated_reclaimable_bytes": .number(Double(cat.estimatedReclaimableBytes)),
                        "is_read_only_protected": .bool(cat.isReadOnlyProtected)
                    ])
                })
            ]),
            "simulator": .object([
                "simctl_executable_path": sim.simctlExecutablePath.map { .string(redact($0)) } ?? .null,
                "total_device_count": .number(Double(sim.totalDeviceCount)),
                "booted_device_count": .number(Double(sim.bootedDeviceCount)),
                "unavailable_device_count": .number(Double(sim.unavailableDeviceCount)),
                "unavailable_shutdown_count": .number(Double(sim.unavailableShutdownCount)),
                "unavailable_bytes": .number(Double(sim.unavailableBytes)),
                "available_devices_bytes": .number(Double(sim.availableDevicesBytes)),
                "core_simulator_cache_path": .string(redact(sim.coreSimulatorCachePath)),
                "core_simulator_cache_bytes": .number(Double(sim.coreSimulatorCacheBytes)),
                "can_delete_unavailable_devices": .bool(sim.canDeleteUnavailableDevices),
                "can_trash_core_simulator_caches": .bool(sim.canTrashCoreSimulatorCaches),
                "runtime_total_bytes": .number(Double(sim.runtimeTotalBytes)),
                "runtime_deletable_bytes": .number(Double(sim.runtimeDeletableBytes)),
                "diagnostic": .string(redact(sim.diagnostic)),
                "top_devices": .array(sim.topDevices.map { dev in
                    .object([
                        "id": .string(dev.id),
                        "name": .string(dev.name),
                        "runtime": .string(dev.runtimeDisplayName),
                        "state": .string(dev.state),
                        "is_available": .bool(dev.isAvailable),
                        "data_bytes": .number(Double(dev.dataBytes)),
                        "data_path": dev.dataPath.map { .string(redact($0)) } ?? .null
                    ])
                }),
                "runtimes": .array(sim.runtimes.map { rt in
                    .object([
                        "identifier": .string(rt.identifier),
                        "name": .string(rt.name),
                        "build": .string(rt.build),
                        "size_bytes": .number(Double(rt.sizeBytes)),
                        "state": .string(rt.state),
                        "deletable": .bool(rt.deletable)
                    ])
                })
            ])
        ])
    }

    private func scanJSON(_ scan: CleanNestCLIScanResult, dryRun: Bool) -> JSONValue {
        let items = scan.snapshot.items
        let totalBytes = items.reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes) }
        let recommendedItems = items.filter(\.isRecommended)
        let recommendedBytes = recommendedItems.reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes) }
        return .object([
            "schema_version": .number(1),
            "captured_at": .string(Self.iso8601(scan.snapshot.generatedAt)),
            "read_only": .bool(true),
            "dry_run": .bool(true),
            "requested_dry_run": .bool(dryRun),
            "source": .string(scan.source),
            "candidate_count": .number(Double(items.count)),
            "total_bytes": .number(Double(totalBytes)),
            "recommended_count": .number(Double(recommendedItems.count)),
            "recommended_bytes": .number(Double(recommendedBytes)),
            "items": .array(items.map { item in
                .object([
                    "token": .string(item.token),
                    "name": .string(item.name),
                    "kind": .string(item.kind.rawValue),
                    "allocated_bytes": .number(Double(item.allocatedBytes)),
                    "modified_at": item.modifiedAt.map { .string(Self.iso8601($0)) } ?? .null,
                    "is_recommended": .bool(item.isRecommended),
                    "detail": .string(redact(item.detail)),
                    "path_hint": .string(redact(item.pathHint))
                ])
            })
        ])
    }

    // MARK: - Human-Readable Table Formatters

    private func renderStatusHuman(_ status: CleanNestCLIStatusSnapshot) -> String {
        let sandbox = status.memorySandbox
        let monitor = status.monitor
        var lines: [String] = []
        lines.append("CleanNest Status (\(CleanNestVersion.current) Build \(CleanNestVersion.build)) — read-only")
        lines.append(String(repeating: "-", count: 72))

        let cpuText = monitor.cpuUsage.map { String(format: "%.1f%%", $0) } ?? "N/A"
        let tempText = monitor.temperatureCelsius.map { String(format: "%.1f°C", $0) } ?? "N/A"
        let fanText: String
        if monitor.fanCount == 0 {
            fanText = "Fanless"
        } else if let rpm = monitor.fanRPM {
            fanText = "\(Int(rpm.rounded())) RPM"
        } else {
            fanText = "N/A"
        }
        let running = status.localModels.instances.filter { $0.phase == .runningHealthy || $0.phase == .runningUnverified }
        lines.append("System : CPU \(cpuText) | Temp \(tempText) (\(monitor.thermalState.rawValue)) | Fan \(fanText) | Pressure \(sandbox.pressureLevel.rawValue)")
        lines.append("Power  : \(Self.powerFlowLine(monitor.powerFlow))")
        lines.append("CPU clusters : \(Self.clusterFrequencyLine(monitor.clusterFrequencies))")
        let attribution = ThermalThrottleAttribution.make(
            thermalState: monitor.thermalState,
            activeLocalInferenceCount: running.count
        )
        lines.append("Thermal link : \(attribution.summary)")

        if let volume = status.diskVolume {
            let purgeable = volume.reclaimableCapacityBytes.map { " (system purgeable est. \(CleanNestFormatting.bytes($0)))" } ?? ""
            lines.append("APFS   : \(CleanNestFormatting.bytes(volume.availableBytes)) available / \(CleanNestFormatting.bytes(volume.totalBytes)) total on \(volume.volumeName)\(purgeable)")
        } else if let free = monitor.diskFreeBytes {
            lines.append("APFS   : \(CleanNestFormatting.bytes(free)) available")
        }

        lines.append("")
        lines.append("Unified Memory Sandbox (\(CleanNestFormatting.memoryBytes(sandbox.totalUsedBytes)) / \(CleanNestFormatting.memoryBytes(sandbox.totalPhysicalBytes)), \(String(format: "%.1f%%", sandbox.usedPercent)))")
        lines.append(formatTable(
            headers: ["BUCKET", "SIZE", "SHARE", "PROCS"],
            rows: sandbox.buckets.map { bucket in
                [
                    bucket.kind.rawValue,
                    CleanNestFormatting.memoryBytes(bucket.bytes),
                    String(format: "%.1f%%", bucket.shareOfTotal * 100.0),
                    bucket.processCount > 0 ? "\(bucket.processCount)" : "-"
                ]
            }
        ))
        lines.append("Safe Model Headroom : \(CleanNestFormatting.memoryBytes(sandbox.safeModelHeadroomBytes)) (if models unloaded: \(CleanNestFormatting.memoryBytes(sandbox.headroomIfModelsUnloadedBytes)))")
        lines.append("Highest Fit Tier    : \(sandbox.highestComfortableTier?.displayName ?? "None") | Swap: \(CleanNestFormatting.memoryBytes(sandbox.swapUsedBytes))")

        lines.append("")
        if running.isEmpty {
            lines.append("Local Models : None running (\(status.localModels.phase.rawValue))")
        } else {
            lines.append("Local Models : \(running.count) running")
            for instance in running {
                let modelsText = instance.modelIDs.isEmpty
                    ? (instance.defaultModelID ?? "-")
                    : instance.modelIDs.joined(separator: ", ")
                let pidText = instance.process.map { "PID \($0.pid)" } ?? "-"
                lines.append("  - \(instance.platform.rawValue) [\(instance.phase.rawValue), \(instance.exposure.rawValue), \(pidText)]: \(redact(modelsText))")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private func renderPortsHuman(
        snapshot: LocalPortRadarSnapshot,
        entries: [ListeningPortEntry],
        conflicts: [PortConflictGroup]
    ) -> String {
        var lines: [String] = []
        lines.append("CleanNest Listening Ports — \(entries.count) endpoints (\(Set(entries.map(\.port)).count) ports, \(entries.filter(\.isGitWorktree).count) worktrees, \(entries.filter(\.isExposedToLAN).count) LAN-exposed)")
        lines.append(String(repeating: "-", count: 72))
        if entries.isEmpty {
            lines.append("No matching listening TCP ports found.")
        } else {
            lines.append(formatTable(
                headers: ["PORT", "BIND", "SCOPE", "PID", "PROCESS", "GIT / WORKTREE"],
                rows: entries.map { entry in
                    let scope = entry.isExposedToLAN ? "LAN!" : "loopback"
                    let gitDesc = entry.gitAttribution?.displaySummary ?? "-"
                    return [
                        "\(entry.port)",
                        entry.bindAddress,
                        scope,
                        "\(entry.pid)",
                        entry.processName,
                        gitDesc
                    ]
                }
            ))
        }
        if !conflicts.isEmpty {
            lines.append("")
            lines.append("Port Conflicts (\(conflicts.count)):")
            for group in conflicts {
                lines.append("  - Port \(group.port): PIDs \(group.distinctProcessIDs.map(String.init).joined(separator: ", "))")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private func renderOrphansHuman(_ snapshot: AgentProcessTopologySnapshot) -> String {
        var lines: [String] = []
        lines.append("CleanNest Agent & MCP Topology — \(snapshot.orphanCount) orphan candidate(s), \(snapshot.activeAttachedNodes.count) active, \(snapshot.managedServiceNodes.count) managed")
        lines.append(String(repeating: "-", count: 72))
        if snapshot.orphanedCandidates.isEmpty {
            lines.append("No orphaned MCP or Agent worker candidates detected.")
        } else {
            lines.append("Reclaimable orphan memory: \(CleanNestFormatting.memoryBytes(snapshot.reclaimableOrphanBytes))")
            lines.append("")
            lines.append(formatTable(
                headers: ["PID", "ROLE", "NAME", "MEMORY", "AGE", "SIGNATURE"],
                rows: snapshot.orphanedCandidates.map { node in
                    [
                        "\(node.pid)",
                        node.role.rawValue,
                        redact(node.displayName),
                        CleanNestFormatting.memoryBytes(node.physicalFootprintBytes),
                        formatAgeASCII(node.ageSeconds),
                        redact(node.matchedSignature)
                    ]
                }
            ))
            lines.append("")
            lines.append("Note: cleannest CLI is strictly read-only. Reap orphans inside CleanNest GUI after 4-tuple review.")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private func renderDoctorHuman(_ report: MacDevDoctorReport) -> String {
        let battery = report.hardwareLongevity.battery
        let storage = report.hardwareLongevity.storage
        let arch = report.architectureAudit
        let toolchain = report.toolchainHealth
        var lines: [String] = []
        lines.append("CleanNest Mac Dev Doctor — Health Score \(report.healthScore)/100")
        lines.append(String(repeating: "-", count: 72))

        let batteryLine: String
        if battery.availability == .noInternalBattery {
            batteryLine = "No internal battery (Desktop Mac)"
        } else {
            let health = battery.healthPercent.map { String(format: "%.1f%%", $0) } ?? "N/A"
            let cycles = battery.cycleCount.map(String.init) ?? "N/A"
            let watts = battery.powerWatts.map { String(format: "%.1fW", $0) } ?? "N/A"
            batteryLine = "\(battery.availability.rawValue) | Health \(health) | Cycles \(cycles) | Power \(watts)"
        }
        let wearText = storage.percentageUsed.map { "\($0)% used" } ?? "wear N/A"
        let writtenText = storage.dataWrittenBytes.map { CleanNestFormatting.bytes($0) } ?? "N/A"
        lines.append("Battery      : \(batteryLine)")
        lines.append("NVMe SMART   : \(storage.status.rawValue) | \(storage.mediaName ?? "Startup Disk") | \(wearText) | Written \(writtenText)")
        lines.append("Architecture : ARM64 Native \(arch.appleSiliconNativeCount) | Universal2 \(arch.universal2Count) | Intel-only Apps \(arch.intelOnlyApps.count) | Intel-only CLI \(arch.intelOnlyCLIBinaries.count) | Rosetta Active \(arch.runningRosettaProcesses.count) (third-party \(arch.thirdPartyRosettaProcesses.count), system \(arch.systemBuiltinRosettaProcesses.count))")
        lines.append("LaunchAgents : Total \(report.launchAgents.count) | Orphaned User \(report.orphanedUserLaunchAgents.count) | Orphaned System \(report.orphanedSystemLaunchAgents.count) | Invalid \(report.invalidLaunchAgents.count)")
        if !report.invalidLaunchAgents.isEmpty {
            lines.append("")
            lines.append("Invalid LaunchAgents:")
            for entry in report.invalidLaunchAgents.prefix(12) {
                lines.append("  - \(redact(entry.label)): \(redact(entry.detail))")
            }
        }
        if !arch.thirdPartyRosettaProcesses.isEmpty {
            lines.append("")
            lines.append("Third-party Rosetta processes:")
            for proc in arch.thirdPartyRosettaProcesses.prefix(12) {
                let path = proc.executablePath.map { redact($0) } ?? "path unavailable"
                lines.append("  - \(redact(proc.name)) (PID \(proc.pid)): translated third-party executable at \(path)")
            }
        }
        lines.append("Toolchain    : Xcode CLT \(toolchain.isXcodeCLTInstalled ? "OK" : "Missing") | PATH Order Conflict \(toolchain.hasAppleSiliconPathOrderConflict ? "YES" : "No") | Shadows \(toolchain.commandShadows.count) | Broken Symlinks \(toolchain.brokenSymlinks.count)")

        if !report.recommendations.isEmpty {
            lines.append("")
            lines.append("Recommendations:")
            for item in report.recommendations {
                lines.append("  - \(redact(item))")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private func renderContainersHuman(_ snapshot: ContainerSimulatorSnapshot) -> String {
        var lines: [String] = []
        lines.append("CleanNest Containers & Xcode Simulators — read-only")
        lines.append(String(repeating: "-", count: 72))
        lines.append("Virtual Disks Physical : \(CleanNestFormatting.bytes(snapshot.totalVirtualDiskAllocatedBytes)) (apparent sparse logical: \(CleanNestFormatting.bytes(snapshot.totalVirtualDiskLogicalBytes)))")
        lines.append("Safe Reclaimable Est.  : \(CleanNestFormatting.bytes(snapshot.totalSafeReclaimableBytes))")
        lines.append("")
        lines.append("Container Virtual Disks:")
        lines.append(formatTable(
            headers: ["ENGINE", "PRESENT", "APFS ALLOCATED", "SPARSE LOGICAL", "PATH"],
            rows: snapshot.virtualDisks.map { disk in
                [
                    disk.engine.displayName,
                    disk.exists ? "yes" : "no",
                    disk.exists ? CleanNestFormatting.bytes(disk.allocatedBytes) : "-",
                    disk.exists ? CleanNestFormatting.bytes(disk.logicalBytes) : "-",
                    redact(disk.path)
                ]
            }
        ))
        lines.append("")
        lines.append("Docker Daemon (\(snapshot.dockerDaemon.status.rawValue)):")
        if snapshot.dockerDaemon.categories.isEmpty {
            lines.append("  \(redact(snapshot.dockerDaemon.diagnostic))")
        } else {
            lines.append(formatTable(
                headers: ["CATEGORY", "TOTAL", "ACTIVE", "SIZE", "RECLAIMABLE", "GUARD"],
                rows: snapshot.dockerDaemon.categories.map { cat in
                    [
                        cat.kind,
                        "\(cat.totalCount)",
                        "\(cat.activeCount)",
                        cat.sizeText,
                        cat.reclaimableText,
                        cat.isReadOnlyProtected ? "READ-ONLY" : "scoped"
                    ]
                }
            ))
        }
        lines.append("")
        let sim = snapshot.simulator
        lines.append("Xcode CoreSimulator: \(sim.totalDeviceCount) devices (\(sim.bootedDeviceCount) booted, \(sim.unavailableDeviceCount) unavailable = \(CleanNestFormatting.bytes(sim.unavailableBytes))) | Shared Cache \(CleanNestFormatting.bytes(sim.coreSimulatorCacheBytes)) | Runtimes \(sim.runtimes.count) (\(CleanNestFormatting.bytes(sim.runtimeTotalBytes)))")
        if !sim.topDevices.isEmpty {
            lines.append(formatTable(
                headers: ["DEVICE", "RUNTIME", "STATE", "AVAIL", "DATA SIZE"],
                rows: sim.topDevices.prefix(8).map { dev in
                    [
                        dev.name,
                        dev.runtimeDisplayName,
                        dev.state,
                        dev.isAvailable ? "yes" : "no",
                        CleanNestFormatting.bytes(dev.dataBytes)
                    ]
                }
            ))
        }
        lines.append("")
        lines.append("Note: cleannest containers is strictly read-only. Use CleanNest GUI -> Space Governance -> Containers & Simulators to prune safely.")
        return lines.joined(separator: "\n") + "\n"
    }

    private func renderScanHuman(_ scan: CleanNestCLIScanResult) -> String {
        let items = scan.snapshot.items
        let totalBytes = items.reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes) }
        let recItems = items.filter(\.isRecommended)
        let recBytes = recItems.reduce(Int64(0)) { $0 + max(0, $1.allocatedBytes) }
        var lines: [String] = []
        lines.append("CleanNest Read-Only Scan Summary (source: \(scan.source))")
        lines.append(String(repeating: "-", count: 72))
        lines.append("Candidates: \(items.count) (\(CleanNestFormatting.bytes(totalBytes))) | Low-risk recommended: \(recItems.count) (\(CleanNestFormatting.bytes(recBytes)))")
        if items.isEmpty {
            lines.append("No cleanup candidates found.")
        } else {
            lines.append("")
            lines.append(formatTable(
                headers: ["TOKEN", "KIND", "SIZE", "REC", "NAME", "PATH"],
                rows: items.prefix(25).map { item in
                    [
                        item.token,
                        item.kind.rawValue,
                        CleanNestFormatting.bytes(item.allocatedBytes),
                        item.isRecommended ? "yes" : "no",
                        item.name,
                        redact(item.pathHint)
                    ]
                }
            ))
            if items.count > 25 {
                lines.append("... and \(items.count - 25) more item(s). Use --json for full output.")
            }
        }
        lines.append("")
        lines.append("Note: cleannest scan is strictly read-only. Review and confirm cleanup inside CleanNest GUI.")
        return lines.joined(separator: "\n") + "\n"
    }

    public func advisorJSON(_ report: SpaceSavingAdvisorReport, limit: Int = 50) -> JSONValue {
        CleanNestADEJSONEncoder(homeDirectory: homeDirectory).advisorJSON(report, limit: limit)
    }

    private func renderAdvisorHuman(_ report: SpaceSavingAdvisorReport) -> String {
        var lines: [String] = []
        lines.append("CleanNest 7-Dimension Read-Only Space-Saving Advisor")
        lines.append(String(repeating: "-", count: 76))
        lines.append(
            "Safe Immediate: \(CleanNestFormatting.bytes(report.safeImmediateBytes)) | "
            + "Reviewable Assets: \(CleanNestFormatting.bytes(report.reviewableAssetBytes)) | "
            + "APFS Available: \(CleanNestFormatting.bytes(report.volumeAvailableBytes))"
        )
        if report.trashEvidence.effectivePendingBytes > 0 {
            lines.append("Pending in macOS Trash: \(CleanNestFormatting.bytes(report.trashEvidence.effectivePendingBytes)) (empty Trash in Finder to reclaim APFS blocks)")
        }
        if !report.recommendations.isEmpty {
            lines.append("")
            lines.append(formatTable(
                headers: ["TIER", "BADGE", "ESTIMATED", "ITEMS", "TITLE"],
                rows: report.recommendations.prefix(20).map { rec in
                    [
                        rec.tier.rawValue,
                        rec.badge,
                        CleanNestFormatting.bytes(rec.estimatedBytes),
                        "\(rec.itemCount)",
                        redact(rec.title)
                    ]
                }
            ))
        }
        if !report.heavyDecisions.isEmpty {
            lines.append("")
            lines.append("Top Heavy Space Items (Read-Only Evidence):")
            lines.append(formatTable(
                headers: ["SIZE", "STATUS", "ITEM", "CLUE"],
                rows: report.heavyDecisions.prefix(12).map { item in
                    [
                        CleanNestFormatting.bytes(item.allocatedBytes),
                        redact(item.statusTag),
                        redact(item.title),
                        redact(item.memoryClue)
                    ]
                }
            ))
        }
        if report.isFastSummary {
            lines.append("Scan mode: fast. Deep directory traversal was skipped; this is a read-only volume summary.")
        }
        lines.append("")
        lines.append("Note: cleannest advisor is 100% read-only. Open CleanNest GUI -> Space Advisor to move selected items to Trash.")
        return lines.joined(separator: "\n") + "\n"
    }

    public func launchAgentDeepAuditJSON(
        _ deepAudit: LaunchAgentDeepAuditReport?,
        limit: Int? = nil
    ) -> JSONValue {
        CleanNestADEJSONEncoder(homeDirectory: homeDirectory)
            .launchAgentDeepAuditJSON(deepAudit, limit: limit)
    }

    public func adeContextTaxJSON(_ report: ADEContextTaxReport, limit: Int = 50) -> JSONValue {
        CleanNestADEJSONEncoder(homeDirectory: homeDirectory)
            .adeContextTaxJSON(report, limit: limit)
    }

    public func ciWorkflowAuditJSON(_ report: CIWorkflowAuditReport, limit: Int = 50) -> JSONValue {
        CleanNestADEJSONEncoder(homeDirectory: homeDirectory)
            .ciWorkflowAuditJSON(report, limit: limit)
    }

    public func adeJSON(_ report: CleanNestCLIADEReport, limit: Int = 50) -> JSONValue {
        CleanNestADEJSONEncoder(homeDirectory: homeDirectory)
            .adeJSON(report, limit: limit)
    }

    private func renderADEHuman(_ report: CleanNestCLIADEReport) -> String {
        let tax = report.contextTax
        let auto = report.automationPrecheck
        let ci = report.ciWorkflows
        var lines: [String] = []
        lines.append("CleanNest ADE Efficiency Audit (Read-Only)")
        lines.append(String(repeating: "-", count: 76))
        lines.append(
            "Resident Prompt: \(CleanNestFormatting.bytes(tax.residentPromptBytes)) | "
            + "Skill Frontmatter: \(CleanNestFormatting.bytes(tax.residentFrontmatterBytes)) | "
            + "Approx Tokens: ~\(Self.formatASCIIInteger(tax.approximateResidentTokens))"
        )

        if !tax.promptFiles.isEmpty {
            lines.append("")
            lines.append(formatTable(
                headers: ["HARNESS", "ROLE", "BYTES", "~TOKENS", "FLAGS", "PATH"],
                rows: tax.promptFiles.prefix(50).map { item in
                    let tokenText = item.approximateTokens.map { Self.formatASCIIInteger($0) } ?? "-"
                    let flagText: String
                    if item.reasons.contains(.memoryOverByteBudget) || item.reasons.contains(.memoryOverEntryBudget) {
                        flagText = "OVER"
                    } else if item.evidence == .uncertain || !item.reasons.isEmpty {
                        flagText = "UNCERTAIN"
                    } else {
                        flagText = "-"
                    }
                    return [
                        item.harness.rawValue,
                        item.role.rawValue,
                        CleanNestFormatting.bytes(item.byteCount),
                        tokenText,
                        flagText,
                        redactBounded(item.path, maximumLength: 260)
                    ]
                }
            ))
        }

        let oversizedCount = tax.skills.filter {
            ($0.frontmatterBytes ?? 0) > ADEContextTaxLimits.frontmatterByteBudget
        }.count
        let driftedHardCopyCount = tax.skills.filter { $0.syncState == .driftedHardCopy }.count
        let duplicateHardCopyCount = tax.skills.filter { $0.syncState == .duplicateHardCopyInSync }.count
        let divergentCopiesCount = tax.skills.filter { $0.syncState == .divergentCopies }.count
        let brokenLinkCount = tax.skills.filter { $0.syncState == .brokenOrOutOfScopeLink }.count
        var syncParts: [String] = ["\(driftedHardCopyCount) drifted hard copy"]
        if duplicateHardCopyCount > 0 {
            syncParts.append("\(duplicateHardCopyCount) duplicate hard copy in sync")
        }
        if divergentCopiesCount > 0 {
            syncParts.append("\(divergentCopiesCount) divergent copies")
        }
        if brokenLinkCount > 0 {
            syncParts.append("\(brokenLinkCount) broken/out-of-scope link")
        }

        lines.append("")
        lines.append("Skills: \(oversizedCount) oversized frontmatter (>1 KB), \(syncParts.joined(separator: ", "))")

        switch auto.availability {
        case .available:
            lines.append("Automations: \(auto.missingPrecheckCount) hourly-or-faster without --precheck (Orca)")
        case .orcaNotInstalled:
            lines.append("Automations: unavailable (Orca CLI not found)")
        case .untrustedExecutable:
            lines.append("Automations: unavailable (Orca CLI trust check failed)")
        case .commandFailed:
            lines.append("Automations: unavailable (Orca CLI command failed)")
        case .malformedOutput:
            lines.append("Automations: unavailable (Orca CLI returned malformed output)")
        }

        switch ci.status {
        case .noAuthorizedWorkspace:
            lines.append("CI Workflows: no authorized workspaces (authorize workspaces in CleanNest to enable)")
        case .complete, .partial:
            let macOSFindingCount = ci.repositories.reduce(0) { acc, repo in
                acc + repo.findings.filter { $0.costClass == .macOSRunner }.count
            }
            let partialSuffix = ci.status == .partial ? " [partial]" : ""
            lines.append(
                "CI Workflows: \(ci.findingCount) findings across \(ci.scannedRepositoryCount) repositories "
                + "(\(macOSFindingCount) on macOS runners)\(partialSuffix)"
            )
        }

        lines.append("")
        lines.append("Note: cleannest ade is 100% read-only. Token counts are byte-based estimates, not tokenizer output.")
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - Utilities

    private func jsonResult(_ value: JSONValue) -> CleanNestCLIResult {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value),
              let text = String(data: data, encoding: .utf8) else {
            return CleanNestCLIResult(
                exitCode: 1,
                stdout: "",
                stderr: "error: failed to encode JSON output\n"
            )
        }
        return CleanNestCLIResult(exitCode: 0, stdout: text + "\n")
    }

    private func redact(_ value: String) -> String {
        var text = value
        for variant in homeRedactionVariants() {
            text = text.replacingOccurrences(of: variant, with: "~")
        }
        let homeStripped = LocalPortPathRedactor.redact(text, homeDirectory: homeDirectory, maximumLength: 512)
        return CommandArgumentRedactor.redact(string: homeStripped, homeDirectory: homeDirectory.path)
    }

    private func redactBounded(_ value: String, maximumLength: Int) -> String {
        var text = value
        for variant in homeRedactionVariants() {
            text = text.replacingOccurrences(of: variant, with: "~")
        }
        let clean = CleanNestText.stripControlCharacters(text[...], keepingNewlines: true)
        return String(clean.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines).prefix(maximumLength))
    }

    private func homeRedactionVariants() -> [String] {
        let bases = [
            homeDirectory.standardizedFileURL.path,
            homeDirectory.standardizedFileURL.resolvingSymlinksInPath().path,
            FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path,
            FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.resolvingSymlinksInPath().path
        ]
        var variants = Set<String>()
        for raw in bases {
            var normalized = raw
            while normalized.count > 1 && normalized.hasSuffix("/") {
                normalized.removeLast()
            }
            guard !normalized.isEmpty, normalized != "/" else { continue }
            variants.insert(normalized)
            if normalized.hasPrefix("/private/") {
                let stripped = String(normalized.dropFirst("/private".count))
                if !stripped.isEmpty && stripped != "/" {
                    variants.insert(stripped)
                }
            } else if normalized.hasPrefix("/var/") || normalized == "/var"
                || normalized.hasPrefix("/tmp/") || normalized == "/tmp"
                || normalized.hasPrefix("/Users/") {
                variants.insert("/private" + normalized)
            }
        }
        return variants.sorted { $0.count > $1.count }
    }

    internal static func formatASCIIInteger(_ value: Int) -> String {
        let negative = value < 0
        let digits = Array(String(value.magnitude))
        var result: [Character] = []
        for (offset, ch) in digits.reversed().enumerated() {
            if offset > 0 && offset % 3 == 0 {
                result.append(",")
            }
            result.append(ch)
        }
        let formatted = String(result.reversed())
        return negative ? "-" + formatted : formatted
    }

    private func formatAgeASCII(_ seconds: TimeInterval) -> String {
        let clamped = max(0, Int(seconds.isFinite ? seconds : 0))
        if clamped < 60 { return "\(clamped)s" }
        let minutes = clamped / 60
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h\(minutes % 60)m" }
        return "\(hours / 24)d\(hours % 24)h"
    }

    private static func powerFlowLine(_ flow: SystemPowerFlowSnapshot) -> String {
        func watts(_ value: Double?) -> String {
            guard let value else { return "N/A" }
            return String(format: "%.1f W", value)
        }
        return "system \(watts(flow.systemLoadWatts)) | adapter \(watts(flow.adapterInputWatts)) | battery \(watts(flow.batteryNetWatts))"
    }

    private static func clusterFrequencyLine(_ snapshot: CPUClusterFrequencySnapshot?) -> String {
        guard let snapshot, !snapshot.clusters.isEmpty else { return "N/A" }
        return snapshot.clusters.map { cluster in
            let current = cluster.currentHertz.map { String(format: "%.2f", $0 / 1_000_000_000) } ?? "N/A"
            let maximum = String(format: "%.2f", cluster.maximumHertz / 1_000_000_000)
            let label: String
            switch cluster.role {
            case .efficiency: label = "E"
            case .performance: label = "P"
            case .performanceSuper: label = "S"
            }
            return "\(label) \(current)/\(maximum) GHz"
        }.joined(separator: " | ")
    }

    private func formatTable(headers: [String], rows: [[String]]) -> String {
        var widths = headers.map(\.count)
        for row in rows {
            for (index, cell) in row.enumerated() where index < widths.count {
                widths[index] = max(widths[index], cell.count)
            }
        }
        func renderRow(_ cells: [String]) -> String {
            cells.enumerated().map { index, cell in
                let width = index < widths.count ? widths[index] : cell.count
                if index == cells.count - 1 {
                    return cell
                }
                let pad = max(0, width - cell.count)
                return cell + String(repeating: " ", count: pad)
            }.joined(separator: "  ")
        }
        var lines = [renderRow(headers)]
        lines.append(widths.map { String(repeating: "-", count: max(3, $0)) }.joined(separator: "  "))
        for row in rows {
            lines.append(renderRow(row))
        }
        return lines.joined(separator: "\n")
    }

    private static func iso8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}

/// Pure, side-effect-free JSON serializer for Space Advisor, LaunchAgent deep audit,
/// ADE context tax, and CI workflow audit payloads. Shared by CLI and read-only MCP
/// without referencing `CleanNestCLIRunner` or any live capture closures.
public struct CleanNestADEJSONEncoder: Sendable {
    public let homeDirectory: URL

    public init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.homeDirectory = homeDirectory
    }

    public func advisorJSON(_ report: SpaceSavingAdvisorReport, limit: Int = 50) -> JSONValue {
        let clampedLimit = max(1, min(50, limit))
        let volumeObj: JSONValue = .object([
            "total_bytes": .number(Double(report.volumeTotalBytes)),
            "used_bytes": .number(Double(report.volumeUsedBytes)),
            "available_bytes": .number(Double(report.volumeAvailableBytes)),
            "apfs_purgeable_bytes": .number(Double(report.apfsPurgeableBytes)),
            "projected_available_after_safe_bytes": .number(Double(report.projectedAvailableBytesAfterSafeCleanup))
        ])
        let summaryObj: JSONValue = .object([
            "safe_immediate_bytes": .number(Double(report.safeImmediateBytes)),
            "reviewable_asset_bytes": .number(Double(report.reviewableAssetBytes)),
            "total_actionable_bytes": .number(Double(report.totalActionableBytes)),
            "ready_native_tool_count": .number(Double(report.readyNativeToolCount)),
            "trash_pending_bytes": .number(Double(report.trashEvidence.effectivePendingBytes)),
            "trash_tcc_restricted": .bool(report.trashEvidence.trashIsTCCRestricted)
        ])
        let recsArr: [JSONValue] = report.recommendations.prefix(clampedLimit).map { rec -> JSONValue in
            let contextVal: JSONValue = rec.contextLabel.map { .string(redact($0)) } ?? .null
            return .object([
                "id": .string(rec.id),
                "tier": .string(rec.tier.rawValue),
                "badge": .string(rec.badge),
                "title": .string(redact(rec.title)),
                "context": contextVal,
                "summary": .string(redact(rec.summary)),
                "estimated_bytes": .number(Double(rec.estimatedBytes)),
                "item_count": .number(Double(rec.itemCount))
            ])
        }
        let trapsArr: [JSONValue] = report.safeTrapHighlights.prefix(clampedLimit).map { trap -> JSONValue in
            let revealVal: JSONValue = trap.revealPath.isEmpty ? .null : .string(redact(trap.revealPath))
            return .object([
                "id": .string(redact(trap.id)),
                "title": .string(redact(trap.title)),
                "subtitle": .string(redact(trap.subtitle)),
                "allocated_bytes": .number(Double(trap.allocatedBytes)),
                "reveal_path": revealVal
            ])
        }
        let heavyArr: [JSONValue] = report.heavyDecisions.prefix(clampedLimit).map { heavy -> JSONValue in
            .object([
                "id": .string(redact(heavy.id)),
                "title": .string(redact(heavy.title)),
                "status_tag": .string(redact(heavy.statusTag)),
                "allocated_bytes": .number(Double(heavy.allocatedBytes)),
                "is_active_or_locked": .bool(heavy.isActiveOrLocked),
                "what_is_it": .string(redact(heavy.whatIsIt)),
                "memory_clue": .string(redact(heavy.memoryClue)),
                "deletion_impact": .string(redact(heavy.deletionImpact))
            ])
        }
        var payload: [String: JSONValue] = [
            "schema_version": .number(1),
            "version": .string(CleanNestVersion.current),
            "build": .string(CleanNestVersion.build),
            "generated_at": .string(Self.iso8601(report.generatedAt)),
            "read_only": .bool(true),
            "volume": volumeObj,
            "summary": summaryObj,
            "recommendations": .array(recsArr),
            "safe_trap_highlights": .array(trapsArr),
            "heavy_decisions": .array(heavyArr)
        ]
        if report.isFastSummary {
            payload["scan_mode"] = .string("fast")
        }
        return .object(payload)
    }

    public func launchAgentDeepAuditJSON(
        _ deepAudit: LaunchAgentDeepAuditReport?,
        limit: Int? = nil
    ) -> JSONValue {
        guard let deepAudit else { return .null }
        let verifiedCount = deepAudit.findings.filter { $0.evidence == .verified }.count
        let uncertainCount = deepAudit.findings.filter { $0.evidence == .uncertain }.count
        let verifiedColdWeightBytes = deepAudit.findings.reduce(Int64(0)) { partial, finding in
            guard finding.evidence == .verified, let cold = finding.coldWeights else { return partial }
            return partial + max(0, cold.exclusiveBytes)
        }
        let limitedFindings: [LaunchAgentDeepFinding]
        if let limit {
            limitedFindings = Array(deepAudit.findings.prefix(max(1, limit)))
        } else {
            limitedFindings = deepAudit.findings
        }
        let findingsArray: [JSONValue] = limitedFindings.map { finding in
            .object([
                "kind": .string(finding.kind.rawValue),
                "label": finding.label.map { .string(redactBounded($0, maximumLength: 180)) } ?? .null,
                "plist_path": finding.plistPath.map { .string(redactBounded($0, maximumLength: 260)) } ?? .null,
                "target_path": finding.targetPath.map { .string(redactBounded($0, maximumLength: 260)) } ?? .null,
                "evidence": .string(finding.evidence.rawValue),
                "reasons": .array(finding.reasons.map { .string($0.rawValue) })
            ])
        }
        let allColdWeightFindings = deepAudit.findings.filter { $0.coldWeights != nil }
        let limitedColdWeightFindings: [LaunchAgentDeepFinding]
        if let limit {
            limitedColdWeightFindings = Array(allColdWeightFindings.prefix(max(1, limit)))
        } else {
            limitedColdWeightFindings = allColdWeightFindings
        }
        let coldWeightLinksArray: [JSONValue] = limitedColdWeightFindings.compactMap { finding -> JSONValue? in
            guard let link = finding.coldWeights else { return nil }
            return .object([
                "supervisor_label": .string(redactBounded(link.supervisorLabel, maximumLength: 180)),
                "platform": .string(link.platform.rawValue),
                "is_disabled": .bool(link.isDisabled),
                "is_loaded": .bool(link.isLoaded),
                "model_entry_ids": .array(link.modelEntryIDs.map { .string(redactBounded($0, maximumLength: 200)) }),
                "exclusive_bytes": .number(Double(link.exclusiveBytes)),
                "weights_locked": .bool(link.weightsLocked),
                "evidence": .string(finding.evidence.rawValue)
            ])
        }
        return .object([
            "captured_at": .string(Self.iso8601(deepAudit.capturedAt)),
            "is_partial": .bool(deepAudit.isPartial),
            "launchctl_available": .bool(deepAudit.launchctlAvailable),
            "verified_finding_count": .number(Double(verifiedCount)),
            "uncertain_finding_count": .number(Double(uncertainCount)),
            "total_cold_weight_bytes": .number(Double(verifiedColdWeightBytes)),
            "findings": .array(findingsArray),
            "cold_weight_links": .array(coldWeightLinksArray)
        ])
    }

    public func adeContextTaxJSON(_ report: ADEContextTaxReport, limit: Int = 50) -> JSONValue {
        let clampedLimit = max(1, min(50, limit))
        let canonicalRoots = ["mirasim", "agents", "claude", "codex"]
        let rootSummaryByName = Dictionary(
            report.skillRoots.map { ($0.rootName, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        let promptItems: [JSONValue] = report.promptFiles.prefix(clampedLimit).map { item in
            .object([
                "harness": .string(item.harness.rawValue),
                "role": .string(item.role.rawValue),
                "owner": item.ownerName.map { .string(redactBounded($0, maximumLength: 80)) } ?? .null,
                "path": .string(redactBounded(item.path, maximumLength: 260)),
                "bytes": .number(Double(item.byteCount)),
                "lines": item.lineCount.map { .number(Double($0)) } ?? .null,
                "approximate_tokens": item.approximateTokens.map { .number(Double($0)) } ?? .null,
                "memory_entries": item.memoryEntryCount.map { .number(Double($0)) } ?? .null,
                "evidence": .string(item.evidence.rawValue),
                "reasons": .array(item.reasons.map { .string($0.rawValue) })
            ])
        }

        let oversizedSkills = report.skills
            .filter { ($0.frontmatterBytes ?? 0) > ADEContextTaxLimits.frontmatterByteBudget }
            .sorted { lhs, rhs in
                let lBytes = lhs.frontmatterBytes ?? 0
                let rBytes = rhs.frontmatterBytes ?? 0
                if lBytes != rBytes { return lBytes > rBytes }
                if lhs.rootName != rhs.rootName { return lhs.rootName < rhs.rootName }
                return lhs.path < rhs.path
            }
        let oversizedItems: [JSONValue] = oversizedSkills.prefix(clampedLimit).map { skill in
            .object([
                "root": .string(skill.rootName),
                "skill": .string(redactBounded(skill.displayName, maximumLength: 80)),
                "path": .string(redactBounded(skill.path, maximumLength: 260)),
                "frontmatter_bytes": .number(Double(skill.frontmatterBytes ?? 0))
            ])
        }

        func skillItems(_ skills: [ADESkillTax]) -> [JSONValue] {
            skills.prefix(clampedLimit).map { skill in
                let sanitizedPrefix: JSONValue = skill.sha256Prefix.map {
                    .string(String($0.lowercased().prefix(12)))
                } ?? .null
                return .object([
                    "root": .string(skill.rootName),
                    "skill": .string(redactBounded(skill.displayName, maximumLength: 80)),
                    "path": .string(redactBounded(skill.path, maximumLength: 260)),
                    "install_form": .string(skill.installForm.rawValue),
                    "sync_state": .string(skill.syncState.rawValue),
                    "sha256_prefix": sanitizedPrefix,
                    "evidence": .string(skill.evidence.rawValue)
                ])
            }
        }
        func sortedSkills(_ skills: [ADESkillTax]) -> [ADESkillTax] {
            skills.sorted { lhs, rhs in
                if lhs.rootName != rhs.rootName { return lhs.rootName < rhs.rootName }
                if lhs.displayName != rhs.displayName { return lhs.displayName < rhs.displayName }
                return lhs.path < rhs.path
            }
        }
        let duplicateHardCopies = sortedSkills(report.skills.filter { $0.syncState == .duplicateHardCopyInSync })
        let contentDrifted = sortedSkills(report.skills.filter {
            $0.syncState == .driftedHardCopy || $0.syncState == .divergentCopies
        })
        let driftedSkills = sortedSkills(report.skills.filter {
            $0.syncState == .driftedHardCopy
                || $0.syncState == .divergentCopies
                || $0.syncState == .brokenOrOutOfScopeLink
                || $0.syncState == .duplicateHardCopyInSync
        })
        let duplicateItems = skillItems(duplicateHardCopies)
        let contentDriftedItems = skillItems(contentDrifted)
        let driftedItems = skillItems(driftedSkills)

        let rootItems: [JSONValue] = canonicalRoots.map { rootName in
            let summary = rootSummaryByName[rootName]
                ?? ADESkillRootSummary(rootName: rootName, exists: false, skillCount: 0, frontmatterBytes: 0)
            return .object([
                "root": .string(summary.rootName),
                "exists": .bool(summary.exists),
                "skill_count": .number(Double(summary.skillCount)),
                "frontmatter_bytes": .number(Double(summary.frontmatterBytes))
            ])
        }

        return .object([
            "captured_at": .string(Self.iso8601(report.capturedAt)),
            "is_partial": .bool(report.isPartial),
            "token_method": .string(report.tokenMethod),
            "totals": .object([
                "resident_prompt_bytes": .number(Double(report.residentPromptBytes)),
                "resident_frontmatter_bytes": .number(Double(report.residentFrontmatterBytes)),
                "approximate_resident_tokens": .number(Double(report.approximateResidentTokens)),
                "unreadable_count": .number(Double(report.unreadableCount)),
                "duplicate_hardcopy_count": .number(Double(duplicateHardCopies.count)),
                "content_drifted_count": .number(Double(contentDrifted.count))
            ]),
            "prompt_files": .array(promptItems),
            "oversized_skills": .array(oversizedItems),
            "duplicate_hardcopy_skills": .array(duplicateItems),
            "content_drifted_skills": .array(contentDriftedItems),
            "drifted_skills": .array(driftedItems),
            "skill_roots": .array(rootItems)
        ])
    }

    public func ciWorkflowAuditJSON(_ report: CIWorkflowAuditReport, limit: Int = 50) -> JSONValue {
        let clampedLimit = max(1, min(50, limit))
        let statusValue: String
        switch report.status {
        case .complete:
            statusValue = "complete"
        case .partial:
            statusValue = "partial"
        case .noAuthorizedWorkspace:
            statusValue = "no_authorized_workspace"
        }

        let sortedRepos = report.repositories.sorted { lhs, rhs in
            let lhsHasFindings = !lhs.findings.isEmpty
            let rhsHasFindings = !rhs.findings.isEmpty
            if lhsHasFindings != rhsHasFindings {
                return lhsHasFindings
            }
            return lhs.repositoryPath < rhs.repositoryPath
        }

        let repoItems: [JSONValue] = sortedRepos.prefix(clampedLimit).map { repo in
            .object([
                "path": .string(redactBounded(repo.repositoryPath, maximumLength: 260)),
                "workflow_count": .number(Double(repo.workflowCount)),
                "findings": .array(repo.findings.prefix(100).map { finding in
                    .object([
                        "workflow": .string(redactBounded(finding.workflowFileName, maximumLength: 120)),
                        "kind": .string(finding.kind.rawValue),
                        "cost_class": .string(finding.costClass.rawValue),
                        "triggers": .array(finding.triggers.map { .string($0) }),
                        "evidence": .string(finding.evidence.rawValue)
                    ])
                })
            ])
        }

        return .object([
            "captured_at": .string(Self.iso8601(report.capturedAt)),
            "status": .string(statusValue),
            "scanned_repository_count": .number(Double(report.scannedRepositoryCount)),
            "scanned_workflow_count": .number(Double(report.scannedWorkflowCount)),
            "finding_count": .number(Double(report.findingCount)),
            "repositories": .array(repoItems)
        ])
    }

    public func adeJSON(_ report: CleanNestCLIADEReport, limit: Int = 50) -> JSONValue {
        let clampedLimit = max(1, min(50, limit))
        let auto = report.automationPrecheck
        let automationObj: JSONValue = .object([
            "captured_at": .string(Self.iso8601(auto.capturedAt)),
            "availability": .string(auto.availability.rawValue),
            "missing_precheck_count": .number(Double(auto.missingPrecheckCount)),
            "automations": .array(auto.findings.prefix(clampedLimit).map { finding in
                .object([
                    "id": .string(redactBounded(finding.id, maximumLength: 80)),
                    "name": .string(redactBounded(finding.displayName, maximumLength: 80)),
                    "minimum_interval_seconds": finding.minimumIntervalSeconds.map { .number(Double($0)) } ?? .null,
                    "state": .string(finding.state.rawValue)
                ])
            })
        ])
        return .object([
            "context_tax": adeContextTaxJSON(report.contextTax, limit: clampedLimit),
            "automation_precheck": automationObj,
            "ci_workflows": ciWorkflowAuditJSON(report.ciWorkflows, limit: clampedLimit)
        ])
    }

    private func redact(_ value: String) -> String {
        var text = value
        for variant in homeRedactionVariants() {
            text = text.replacingOccurrences(of: variant, with: "~")
        }
        let homeStripped = LocalPortPathRedactor.redact(text, homeDirectory: homeDirectory, maximumLength: 512)
        return CommandArgumentRedactor.redact(string: homeStripped, homeDirectory: homeDirectory.path)
    }

    private func redactBounded(_ value: String, maximumLength: Int) -> String {
        var text = value
        for variant in homeRedactionVariants() {
            text = text.replacingOccurrences(of: variant, with: "~")
        }
        let clean = CleanNestText.stripControlCharacters(text[...], keepingNewlines: true)
        return String(clean.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines).prefix(maximumLength))
    }

    private func homeRedactionVariants() -> [String] {
        let bases = [
            homeDirectory.standardizedFileURL.path,
            homeDirectory.standardizedFileURL.resolvingSymlinksInPath().path,
            FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path,
            FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.resolvingSymlinksInPath().path
        ]
        var variants = Set<String>()
        for raw in bases {
            var normalized = raw
            while normalized.count > 1 && normalized.hasSuffix("/") {
                normalized.removeLast()
            }
            guard !normalized.isEmpty, normalized != "/" else { continue }
            variants.insert(normalized)
            if normalized.hasPrefix("/private/") {
                let stripped = String(normalized.dropFirst("/private".count))
                if !stripped.isEmpty && stripped != "/" {
                    variants.insert(stripped)
                }
            } else if normalized.hasPrefix("/var/") || normalized == "/var"
                || normalized.hasPrefix("/tmp/") || normalized == "/tmp"
                || normalized.hasPrefix("/Users/") {
                variants.insert("/private" + normalized)
            }
        }
        return variants.sorted { $0.count > $1.count }
    }

    private static func iso8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}

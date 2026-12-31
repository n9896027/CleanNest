import Darwin
import Foundation

public enum JSONValue: Codable, Equatable, Sendable {
    case object([String: JSONValue])
    case array([JSONValue])
    case string(String)
    case number(Double)
    case bool(Bool)
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .object(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }

    public var objectValue: [String: JSONValue]? {
        guard case .object(let value) = self else { return nil }
        return value
    }

    public var stringValue: String? {
        guard case .string(let value) = self else { return nil }
        return value
    }

    public var numberValue: Double? {
        guard case .number(let value) = self else { return nil }
        return value
    }

    public var boolValue: Bool? {
        guard case .bool(let value) = self else { return nil }
        return value
    }
}

private struct MCPActivityRecord: Codable {
    let id: UUID
    let date: Date
    let title: String
    let detail: String
    let outcome: String
    let affectedItems: Int
    let bytes: Int64
}

public actor ReadOnlyMCPServer {
    public static let modernProtocolVersion = "2026-07-28"
    public static let legacyProtocolVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    public static let minimumSupportedLegacyVersion = "2024-11-05"
    public static let defaultFallbackLegacyVersion = "2025-11-25"
    public static let localModelsSnapshotTTL: TimeInterval = 15 * 60
    public static let cleanupPreviewSnapshotTTL: TimeInterval = 15 * 60
    public static let systemDataSnapshotTTL: TimeInterval = 60 * 60
    public static let diskEvidenceSnapshotTTL: TimeInterval = 60 * 60
    public static let maximumMessageBytes = MCPBoundedLineBuffer.maximumLineBytes

    public static func negotiateLegacyProtocolVersion(_ requested: String) -> String? {
        if legacyProtocolVersions.contains(requested) {
            return requested
        }
        guard isValidProtocolVersionDate(requested) else {
            return nil
        }
        if requested < minimumSupportedLegacyVersion {
            return minimumSupportedLegacyVersion
        }
        return defaultFallbackLegacyVersion
    }

    static func isValidProtocolVersionDate(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        guard bytes.count == 10, bytes[4] == 0x2D, bytes[7] == 0x2D else { return false }
        for index in [0, 1, 2, 3, 5, 6, 8, 9] {
            guard (0x30...0x39).contains(bytes[index]) else { return false }
        }
        let month = Int(bytes[5] - 0x30) * 10 + Int(bytes[6] - 0x30)
        let day = Int(bytes[8] - 0x30) * 10 + Int(bytes[9] - 0x30)
        return (1...12).contains(month) && (1...31).contains(day)
    }

    public typealias AgentProcessTreeProvider = @Sendable () async -> AgentProcessTopologySnapshot
    public typealias ListeningPortsProvider = @Sendable () async -> LocalPortRadarSnapshot
    public typealias MemorySandboxProvider = @Sendable () async -> UnifiedMemorySandboxSnapshot
    public typealias DevDoctorProvider = @Sendable () async -> MacDevDoctorReport
    public typealias ContainerSimulatorProvider = @Sendable () async -> ContainerSimulatorSnapshot
    public typealias SpaceAdvisorProvider = @Sendable () async -> SpaceSavingAdvisorReport
    public typealias LocalModelRuntimeProvider = @Sendable () async -> LocalModelRuntimeSnapshot
    public typealias ADEContextTaxProvider = @Sendable () async -> ADEContextTaxReport
    public typealias CIWorkflowAuditProvider = @Sendable () async -> CIWorkflowAuditReport

    private let metrics: MetricsStore
    private let metricsURL: URL
    private let evidenceURL: URL
    private let cleanupURL: URL
    private let activityURL: URL
    private let localModelLedgerURL: URL
    private let systemDataURL: URL
    private let incidentSnapshotsURL: URL
    private let widgetSnapshotURL: URL
    private let processInspector: ProcessMemoryInspector
    private let homeDirectory: URL
    private let agentProcessTreeProvider: AgentProcessTreeProvider
    private let listeningPortsProvider: ListeningPortsProvider
    private let memorySandboxProvider: MemorySandboxProvider
    private let devDoctorProvider: DevDoctorProvider
    private let containerSimulatorProvider: ContainerSimulatorProvider
    private let spaceAdvisorProvider: SpaceAdvisorProvider
    private let modelCommands: @Sendable () async -> [String]
    private let openFiles: StorageOpenFileProbe
    private let localModelRuntimeProvider: LocalModelRuntimeProvider
    private let adeContextTaxProvider: ADEContextTaxProvider
    private let ciWorkflowAuditProvider: CIWorkflowAuditProvider
    private let proBrokerClient: (any ProAutopilotBrokerClient)?
    private var thermalMonitor: NativeSystemMonitor?
    private var negotiatedLegacyVersion: String?

    public init(
        metricsDatabaseURL: URL = CleanNestDataPaths.metricsDatabase(),
        evidenceURL: URL = CleanNestDataPaths.diskEvidenceSnapshot(),
        cleanupURL: URL = CleanNestDataPaths.cleanupPreviewSnapshot(),
        activityURL: URL = CleanNestDataPaths.activityLog(),
        localModelLedgerURL: URL = CleanNestDataPaths.localModelLedgerSnapshot(),
        systemDataURL: URL = CleanNestDataPaths.systemDataSnapshot(),
        incidentSnapshotsURL: URL = CleanNestDataPaths.incidentSnapshots(),
        widgetSnapshotURL: URL = CleanNestDataPaths.widgetSnapshot(),
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        agentProcessTreeProvider: AgentProcessTreeProvider? = nil,
        listeningPortsProvider: ListeningPortsProvider? = nil,
        memorySandboxProvider: MemorySandboxProvider? = nil,
        devDoctorProvider: DevDoctorProvider? = nil,
        containerSimulatorProvider: ContainerSimulatorProvider? = nil,
        spaceAdvisorProvider: SpaceAdvisorProvider? = nil,
        localModelRuntimeProvider: LocalModelRuntimeProvider? = nil,
        liveAdvisorHostOverrides: CleanNestCLIRunner.LiveAdvisorHostScannerOverrides = .live,
        adeContextTaxProvider: ADEContextTaxProvider? = nil,
        ciWorkflowAuditProvider: CIWorkflowAuditProvider? = nil,
        proBrokerClient: (any ProAutopilotBrokerClient)? = nil
    ) {
        let standardizedHome = homeDirectory.standardizedFileURL
        let standardizedSystemDataURL = systemDataURL.standardizedFileURL
        let inspector = ProcessMemoryInspector()
        metrics = MetricsStore(databaseURL: metricsDatabaseURL, access: .readOnly)
        metricsURL = metricsDatabaseURL.standardizedFileURL
        self.evidenceURL = evidenceURL.standardizedFileURL
        self.cleanupURL = cleanupURL.standardizedFileURL
        self.activityURL = activityURL.standardizedFileURL
        self.localModelLedgerURL = localModelLedgerURL.standardizedFileURL
        self.systemDataURL = standardizedSystemDataURL
        self.incidentSnapshotsURL = incidentSnapshotsURL.standardizedFileURL
        self.widgetSnapshotURL = widgetSnapshotURL.standardizedFileURL
        processInspector = inspector
        self.homeDirectory = standardizedHome
        self.agentProcessTreeProvider = agentProcessTreeProvider ?? {
            await AgentProcessTopologyScanner(homeDirectory: standardizedHome.path).scan()
        }
        self.listeningPortsProvider = listeningPortsProvider ?? {
            await LocalPortRadarScanner(homeDirectory: standardizedHome).scanAsync(currentUserOnly: true)
        }
        self.memorySandboxProvider = memorySandboxProvider ?? {
            await Task.detached(priority: .utility) {
                UnifiedMemorySandboxCalculator.sample(inspector: inspector)
            }.value
        }
        self.devDoctorProvider = devDoctorProvider ?? {
            await MacDevDoctorScanner(
                configuration: MacDevDoctorScanner.Configuration(homeDirectory: standardizedHome)
            ).scan()
        }
        self.containerSimulatorProvider = containerSimulatorProvider ?? {
            await ContainerSimulatorAuditor(homeDirectory: standardizedHome).audit()
        }
        let resolvedLocalModelRuntimeProvider: LocalModelRuntimeProvider = localModelRuntimeProvider ?? {
            await LocalModelRuntimeDiscovery().discover()
        }
        self.modelCommands = liveAdvisorHostOverrides.modelCommands
        self.openFiles = liveAdvisorHostOverrides.openFiles
        self.localModelRuntimeProvider = resolvedLocalModelRuntimeProvider
        self.spaceAdvisorProvider = spaceAdvisorProvider ?? {
            await CleanNestCLIRunner.captureLiveAdvisor(
                homeDirectory: standardizedHome,
                systemDataURL: standardizedSystemDataURL,
                runtimeDiscoveryProvider: resolvedLocalModelRuntimeProvider,
                hostScannerOverrides: liveAdvisorHostOverrides
            )
        }
        self.adeContextTaxProvider = adeContextTaxProvider ?? {
            await ADEContextTaxScanner(homeDirectory: standardizedHome).scan()
        }
        self.ciWorkflowAuditProvider = ciWorkflowAuditProvider ?? {
            // Authorized workspace roots live only in CleanNest.app's UserDefaults.standard domain
            // (AppStore.swift:485,563; AppStore+Cleanup.swift:451); standalone MCP passes empty roots.
            await CIWorkflowAuditor(workspaceRoots: []).audit()
        }
        self.proBrokerClient = proBrokerClient
    }

    /// Handles one newline-delimited JSON-RPC message. A nil result means the
    /// input was a notification and must not receive a response.
    public func response(to data: Data) async -> Data? {
        guard data.count <= Self.maximumMessageBytes else {
            return encode(error(id: .null, code: -32600, message: "Request exceeds 1 MiB limit"))
        }

        guard let input = MCPRequestValidation.decode(data) else {
            return encode(error(id: .null, code: -32700, message: "Parse error"))
        }
        guard let request = input.objectValue,
              request["jsonrpc"] == .string("2.0"),
              let method = request["method"]?.stringValue, !method.isEmpty,
              Set(["jsonrpc", "id", "method", "params"]).isSuperset(of: request.keys) else {
            return encode(error(id: .null, code: -32600, message: "Invalid Request"))
        }
        // Notifications never dispatch a tool or change negotiation state.
        guard let id = request["id"] else { return nil }
        guard MCPRequestValidation.validID(id), !method.hasPrefix("notifications/") else {
            return encode(error(id: .null, code: -32600, message: "Invalid Request"))
        }
        guard let params = (request["params"] ?? .object([:])).objectValue,
              MCPRequestValidation.validParams(params, method: method) else {
            return encode(error(id: id, code: -32602, message: "Invalid params"))
        }

        switch method {
        case "server/discover":
            return encode(success(id: id, result: discoverResult(), modern: true))

        case "initialize":
            guard let requested = params["protocolVersion"]?.stringValue,
                  let negotiated = Self.negotiateLegacyProtocolVersion(requested) else {
                return encode(error(id: id, code: -32602, message: "Unsupported protocol version"))
            }
            negotiatedLegacyVersion = negotiated
            let result: JSONValue = .object([
                "protocolVersion": .string(negotiated),
                "capabilities": .object(["tools": .object(["listChanged": .bool(false)])]),
                "serverInfo": .object(["name": .string("CleanNest"), "version": .string(CleanNestVersion.current)]),
                "instructions": .string(effectiveInstructions)
            ])
            return encode(success(id: id, result: result, modern: false))

        case "ping":
            guard let modern = requestEra(params) else {
                return encode(notInitialized(id: id))
            }
            return encode(success(id: id, result: .object([:]), modern: modern))

        case "tools/list":
            guard let modern = requestEra(params) else {
                return encode(notInitialized(id: id))
            }
            var listedTools = Self.tools
            if proBrokerClient != nil {
                listedTools.append(contentsOf: ProAutopilotMCPToolCatalog.toolDescriptors.map(\.mcpJSON))
            }
            var result: [String: JSONValue] = ["tools": .array(listedTools)]
            if modern {
                result["resultType"] = .string("complete")
                result["ttlMs"] = .number(300_000)
                result["cacheScope"] = .string("public")
            }
            return encode(success(id: id, result: .object(result), modern: modern))

        case "tools/call":
            guard let modern = requestEra(params) else {
                return encode(notInitialized(id: id))
            }
            guard let name = params["name"]?.stringValue else {
                return encode(error(id: id, code: -32602, message: "Missing or unknown tool name"))
            }
            let arguments = params["arguments"]?.objectValue ?? [:]
            if let tool = Self.toolDescriptors.first(where: { $0.name == name }) {
                guard MCPRequestValidation.accepts(arguments, for: tool) else {
                    let result = toolErrorResult("Invalid tool arguments", modern: modern)
                    return encode(success(id: id, result: result, modern: modern))
                }
                do {
                    let output = try await call(name: name, arguments: arguments)
                    return encode(success(id: id, result: toolResult(output, modern: modern), modern: modern))
                } catch {
                    // Only messages defined here are safe to expose. Foundation errors
                    // may include local paths, database details or decoder context.
                    let safeMessage = (error as? MCPDataError)?.errorDescription ?? "Local data unavailable"
                    return encode(
                        success(
                            id: id,
                            result: toolErrorResult(safeMessage, modern: modern),
                            modern: modern
                        )
                    )
                }
            }
            if let broker = proBrokerClient,
               let proTool = ProAutopilotMCPToolCatalog.descriptor(named: name) {
                guard ProAutopilotMCPToolCatalog.accepts(arguments, for: proTool) else {
                    let result = toolErrorResult("Invalid tool arguments", modern: modern)
                    return encode(success(id: id, result: result, modern: modern))
                }
                do {
                    let ipcResponse = try await broker.send(
                        ProAutopilotIPCRequest(method: name, arguments: arguments)
                    )
                    if ipcResponse.ok, let payload = ipcResponse.payload {
                        return encode(success(id: id, result: toolResult(payload, modern: modern), modern: modern))
                    }
                    let message = Self.sanitize(
                        ipcResponse.errorMessage ?? "CleanNest Pro broker rejected request",
                        maximumLength: 320
                    )
                    return encode(success(id: id, result: toolErrorResult(message, modern: modern), modern: modern))
                } catch {
                    let safeMessage = (error as? ProAutopilotIPCError)?.errorDescription
                        ?? "CleanNest Pro broker unavailable"
                    return encode(success(id: id, result: toolErrorResult(safeMessage, modern: modern), modern: modern))
                }
            }
            return encode(error(id: id, code: -32602, message: "Missing or unknown tool name"))

        default:
            return encode(error(id: id, code: -32601, message: "Method not found"))
        }
    }

    private func requestEra(_ params: [String: JSONValue]) -> Bool? {
        if params["_meta"]?.objectValue?["io.modelcontextprotocol/protocolVersion"] != nil {
            return true // validated by MCPRequestValidation
        }
        return negotiatedLegacyVersion == nil ? nil : false
    }

    private func call(name: String, arguments: [String: JSONValue]) async throws -> JSONValue {
        // Only schema-validated arguments reach this dispatch table.
        let requestedLimit = arguments["limit"]?.numberValue.flatMap(Int.init(exactly:))
        switch name {
        case "cleannest.server_status":
            let proEnabled = proBrokerClient != nil
            let readOnlyCount = Self.toolNames.count
            let proCount = proEnabled ? ProAutopilotMCPToolCatalog.toolNames.count : 0
            return .object([
                "server": .string(proEnabled ? "CleanNest MCP (17 read-only + 5 tokenized Pro)" : "CleanNest read-only MCP"),
                "version": .string(CleanNestVersion.current),
                "build": .string(CleanNestVersion.build),
                "transport": .string("stdio"),
                "read_only": .bool(!proEnabled),
                "tool_count": .number(Double(readOnlyCount + proCount)),
                "read_only_tool_count": .number(Double(readOnlyCount)),
                "pro_tokenized_tool_count": .number(Double(proCount)),
                "tokenized_pro_bridge_enabled": .bool(proEnabled),
                "metrics_available": .bool(FileManager.default.fileExists(atPath: metricsURL.path)),
                "disk_evidence_available": .bool(FileManager.default.fileExists(atPath: evidenceURL.path)),
                "cleanup_preview_available": .bool(FileManager.default.fileExists(atPath: cleanupURL.path)),
                "activity_available": .bool(FileManager.default.fileExists(atPath: activityURL.path)),
                "local_model_ledger_available": .bool(FileManager.default.fileExists(atPath: localModelLedgerURL.path)),
                "system_data_snapshot_available": .bool(FileManager.default.fileExists(atPath: systemDataURL.path)),
                "incident_snapshots_available": .bool(FileManager.default.fileExists(atPath: incidentSnapshotsURL.path)),
                "widget_snapshot_available": .bool(FileManager.default.fileExists(atPath: widgetSnapshotURL.path))
            ])

        case "cleannest.latest_snapshot":
            guard let sample = try await metrics.latest() else {
                throw MCPDataError.unavailable("CleanNest 尚未保存系统指标。")
            }
            return Self.metricObject(sample)

        case "cleannest.metric_history":
            let rawRange = arguments["range"]?.stringValue ?? MetricHistoryRange.day.rawValue
            guard let range = MetricHistoryRange(rawValue: rawRange) else {
                throw MCPDataError.invalidArgument("range 只能是 hour、day、week 或 month。")
            }
            let samples = try await metrics.samples(
                since: Date().addingTimeInterval(-range.duration),
                limit: requestedLimit ?? range.maximumSamples
            )
            return .object([
                "range": .string(range.rawValue),
                "sample_count": .number(Double(samples.count)),
                "samples": .array(samples.map(Self.metricObject))
            ])

        case "cleannest.top_processes":
            let limit = requestedLimit ?? 10
            let inspector = processInspector
            let processes = await Task.detached(priority: .utility) {
                inspector.topProcesses(limit: limit)
            }.value
            return .object([
                "sampled_at": .string(Self.iso8601(Date())),
                "processes": .array(processes.map { process in
                    .object([
                        "pid": .number(Double(process.pid)),
                        "name": .string(Self.sanitize(process.name, maximumLength: 160)),
                        "application": process.applicationName.map { .string(Self.sanitize($0, maximumLength: 160)) } ?? .null,
                        "physical_footprint_bytes": .number(Double(process.physicalFootprintBytes)),
                        "resident_bytes": .number(Double(process.residentBytes)),
                        "purpose": .string(Self.sanitize(process.purpose, maximumLength: 600)),
                        "protected": .bool(!process.canTerminate)
                    ])
                })
            ])

        case "cleannest.disk_evidence":
            let limit = requestedLimit ?? 16
            let forceFresh = arguments["fresh"]?.boolValue ?? false
            let now = Date()
            guard let report = try DiskEvidencePersistence.load(from: evidenceURL) else {
                throw MCPDataError.unavailable("请先在 CleanNest 中完成一次磁盘分析。")
            }
            let rootExists = Self.diskEvidenceRootExists(
                rootHint: report.rootHint,
                homeDirectory: homeDirectory
            )
            let resolvedRootPath = Self.resolveHintPath(report.rootHint, homeDirectory: homeDirectory)
            let filteredEntries: [DiskEvidenceEntry]
            let validatedAny: Bool
            if rootExists == false {
                filteredEntries = []
                validatedAny = true
            } else {
                var kept: [DiskEvidenceEntry] = []
                var checked = false
                for entry in report.entries {
                    if let resolved = Self.resolveDiskEvidenceEntryPath(
                        entry.relativeHint,
                        rootPath: resolvedRootPath,
                        homeDirectory: homeDirectory
                    ) {
                        checked = true
                        if !Self.lstatExists(atPath: resolved) {
                            continue
                        }
                    }
                    kept.append(entry)
                }
                filteredEntries = kept
                validatedAny = checked || forceFresh
            }
            let trimmed = DiskEvidenceReport(
                schemaVersion: report.schemaVersion,
                generatedAt: report.generatedAt,
                rootHint: report.rootHint,
                entries: Array(filteredEntries.prefix(limit))
            )
            let source = validatedAny ? "validated_cache" : "persisted_snapshot"
            let encoded = try Self.encodedJSONValue(trimmed)
            if case .object(var dict) = encoded {
                dict["root_exists"] = rootExists.map(JSONValue.bool) ?? .null
                for (key, value) in Self.freshnessFields(
                    capturedAt: report.generatedAt,
                    ttlSeconds: Self.diskEvidenceSnapshotTTL,
                    source: source,
                    now: now
                ) {
                    dict[key] = value
                }
                return .object(dict)
            }
            return encoded

        case "cleannest.cleanup_preview":
            let limit = requestedLimit ?? 32
            let forceFresh = arguments["fresh"]?.boolValue ?? false
            let now = Date()
            let home = homeDirectory
            let persisted = try CleanupPreviewPersistence.load(from: cleanupURL)
            let snapshot: CleanupPreviewSnapshot
            let source: String
            if !forceFresh,
               let persisted,
               now.timeIntervalSince(persisted.generatedAt) <= Self.cleanupPreviewSnapshotTTL {
                let validation = Self.validateCleanupPreviewItems(persisted.items, homeDirectory: home)
                if validation.hasMissingEntry {
                    let candidates = await Task.detached(priority: .utility) {
                        await CleanupScanner(homeDirectory: home).scan(includeApplicationCaches: false)
                    }.value
                    snapshot = CleanupPreviewSnapshot.make(candidates: candidates, homeDirectory: home, limit: max(limit, 64))
                    source = "live_scan"
                } else {
                    snapshot = persisted
                    source = validation.validatedAny ? "validated_cache" : "persisted_snapshot"
                }
            } else {
                let candidates = await Task.detached(priority: .utility) {
                    await CleanupScanner(homeDirectory: home).scan(includeApplicationCaches: false)
                }.value
                snapshot = CleanupPreviewSnapshot.make(candidates: candidates, homeDirectory: home, limit: max(limit, 64))
                source = "live_scan"
            }
            let trimmed = CleanupPreviewSnapshot(
                schemaVersion: snapshot.schemaVersion,
                generatedAt: snapshot.generatedAt,
                items: Array(snapshot.items.prefix(limit))
            )
            let encoded = try Self.encodedJSONValue(trimmed)
            if case .object(var dict) = encoded {
                for (key, value) in Self.freshnessFields(
                    capturedAt: snapshot.generatedAt,
                    ttlSeconds: Self.cleanupPreviewSnapshotTTL,
                    source: source,
                    now: now
                ) {
                    dict[key] = value
                }
                return .object(dict)
            }
            return encoded

        case "cleannest.activity_log":
            let limit = requestedLimit ?? 20
            guard FileManager.default.fileExists(atPath: activityURL.path) else {
                return .object(["activities": .array([])])
            }
            let data = try Data(contentsOf: activityURL, options: [.mappedIfSafe])
            guard data.count <= Self.maximumMessageBytes else {
                throw MCPDataError.unavailable("活动记录超过读取上限。")
            }
            let records = try JSONDecoder().decode([MCPActivityRecord].self, from: data)
            return .object([
                "activities": .array(records.prefix(limit).map { record in
                    let isLegacyEngine = record.title.localizedCaseInsensitiveContains("mole")
                        || record.detail.localizedCaseInsensitiveContains("mole")
                    return .object([
                        "date": .string(Self.iso8601(record.date)),
                        "title": .string(redact(record.title, maximumLength: 240)),
                        "detail": .string(redact(record.detail, maximumLength: 800)),
                        "outcome": .string(Self.sanitize(record.outcome, maximumLength: 80)),
                        "affected_items": .number(Double(record.affectedItems)),
                        "bytes": .number(Double(record.bytes)),
                        "legacy_engine": .bool(isLegacyEngine)
                    ])
                })
            ])

        case "cleannest.local_models":
            let limit = requestedLimit ?? 16
            let forceFresh = arguments["fresh"]?.boolValue ?? false
            let now = Date()
            let home = homeDirectory
            let persisted = try LocalModelLedgerPersistence.load(from: localModelLedgerURL)
            let runtimeSnapshot = await localModelRuntimeProvider()
            let ledger: LocalModelStorageLedgerSnapshot
            let source: String
            let runtimeCorrelation: String
            var shouldLiveScan = forceFresh || persisted == nil
            var validatedAny = false
            if !shouldLiveScan, let persisted {
                if now.timeIntervalSince(persisted.capturedAt) > Self.localModelsSnapshotTTL {
                    shouldLiveScan = true
                } else {
                    let validation = Self.validateLocalModelEntries(persisted.entries, homeDirectory: home)
                    validatedAny = validation.validatedAny
                    if validation.hasMissingEntry {
                        shouldLiveScan = true
                    }
                }
            }
            if !shouldLiveScan, let persisted {
                ledger = persisted.correlatingLiveRunningRuntimes(
                    runtimeSnapshot,
                    homeDirectory: home
                )
                source = validatedAny ? "validated_cache" : "persisted_snapshot"
                runtimeCorrelation = "persisted_snapshot_live_runtime"
            } else {
                let commands = await modelCommands()
                let openPaths = await openFiles()
                ledger = await Task.detached(priority: .utility) {
                    LocalModelStorageInspector().inspect(
                        homeDirectory: home,
                        runtimeSnapshot: runtimeSnapshot,
                        processCommands: commands,
                        openFilePaths: openPaths ?? []
                    )
                }.value
                source = "live_scan"
                runtimeCorrelation = "live_bounded_scan"
            }
            var response: [String: JSONValue] = [
                "read_only": .bool(true),
                "cache_review": CleanNestADEJSONEncoder(homeDirectory: home).modelReviewJSON(ledger, limit: limit),
                "runtime_correlation": .string(runtimeCorrelation),
                "ollama_graph_complete": .bool(ledger.ollamaGraphIsComplete),
                "total_physical_bytes": .number(Double(ledger.totalPhysicalBytes)),
                "unlocked_exclusive_bytes": .number(Double(ledger.unlockedExclusiveBytes)),
                "orphan_blob_bytes": .number(Double(ledger.orphanBlobBytes)),
                "orphan_blob_count": .number(Double(ledger.orphanBlobs.count)),
                "locked_entry_count": .number(Double(ledger.lockedEntryCount)),
                "models": .array(ledger.entries.prefix(limit).map { entry in
                    .object([
                        "id": .string(redact(entry.id, maximumLength: 200)),
                        "platform": .string(entry.source.rawValue),
                        "format": .string(entry.format.rawValue),
                        "display_name": .string(redact(entry.displayName, maximumLength: 180)),
                        "display_location": .string(redact(entry.displayLocation, maximumLength: 240)),
                        "logical_bytes": .number(Double(entry.logicalBytes)),
                        "exclusive_bytes": .number(Double(entry.exclusiveBytes)),
                        "shared_bytes": .number(Double(entry.sharedBytes)),
                        "quantization": entry.quantization.map { .string(redact($0, maximumLength: 40)) } ?? .null,
                        "family_key": .string(redact(entry.familyKey, maximumLength: 180)),
                        "shield": entry.shield.map { .string($0.rawValue) } ?? .null,
                        "locked": .bool(entry.isLocked),
                        "lock_reasons": .array(entry.lockReasons.map { .string(redact($0.detail, maximumLength: 200)) })
                    ])
                })
            ]
            for (key, value) in Self.freshnessFields(
                capturedAt: ledger.capturedAt,
                ttlSeconds: Self.localModelsSnapshotTTL,
                source: source,
                now: now
            ) {
                response[key] = value
            }
            return .object(response)

        case "cleannest.system_data_summary":
            let limit = requestedLimit ?? 15
            let forceFresh = arguments["fresh"]?.boolValue ?? false
            let now = Date()
            let home = homeDirectory
            let persisted = try SystemDataReportPersistence.load(from: systemDataURL, homeDirectory: home)
            let report: SystemDataReport
            let source: String
            if !forceFresh,
               let persisted,
               now.timeIntervalSince(persisted.capturedAt) <= Self.systemDataSnapshotTTL {
                report = persisted
                source = "persisted_snapshot"
            } else {
                report = try await SystemDataScanner(maximumEntriesPerLocation: 25_000).scan(
                    homeDirectory: home,
                    protectedAccessConfirmed: false
                )
                source = "live_scan"
            }
            let recon = report.reconciliationSummary()
            let ranked = report.items
                .filter { $0.status != .notFound }
                .sorted { ($0.allocatedBytes ?? -1) > ($1.allocatedBytes ?? -1) }
            var response: [String: JSONValue] = [
                "measured_bytes": .number(Double(report.measuredBytes)),
                "incomplete_count": .number(Double(report.incompleteCount)),
                "protected_gap_count": .number(Double(recon.protectedGapCount)),
                "apfs_purgeable_bytes": .number(Double(recon.apfsPurgeableBytes)),
                "explained_share_of_volume_used": recon.explainedShareOfVolumeUsed.map(JSONValue.number) ?? .null,
                "items": .array(ranked.prefix(limit).map { item in
                    .object([
                        "id": .string(item.location.id),
                        "name": .string(item.location.name),
                        "owner": .string(item.location.owner),
                        "relative_path": .string(item.location.displayPath),
                        "disposition": .string(item.location.disposition.rawValue),
                        "status": .string(item.status.rawValue),
                        "allocated_bytes": item.allocatedBytes.map { .number(Double($0)) } ?? .null
                    ])
                })
            ]
            for (key, value) in Self.freshnessFields(
                capturedAt: report.capturedAt,
                ttlSeconds: Self.systemDataSnapshotTTL,
                source: source,
                now: now
            ) {
                response[key] = value
            }
            return .object(response)

        case "cleannest.agent_process_tree":
            let limit = requestedLimit ?? 40
            let orphansOnly = arguments["orphans_only"]?.boolValue ?? false
            let snapshot = await agentProcessTreeProvider()
            let filteredNodes = orphansOnly ? snapshot.orphanedCandidates : snapshot.nodes
            return .object([
                "captured_at": .string(Self.iso8601(snapshot.capturedAt)),
                "read_only": .bool(true),
                "total_scanned_processes": .number(Double(snapshot.totalScannedProcessCount)),
                "matched_node_count": .number(Double(snapshot.nodes.count)),
                "active_attached_count": .number(Double(snapshot.activeAttachedNodes.count)),
                "managed_service_count": .number(Double(snapshot.managedServiceNodes.count)),
                "orphan_count": .number(Double(snapshot.orphanCount)),
                "reclaimable_orphan_bytes": .number(Double(snapshot.reclaimableOrphanBytes)),
                "launch_agent_query_succeeded": .bool(snapshot.launchAgentQuerySucceeded),
                "diagnostic": .string(redact(snapshot.diagnostic, maximumLength: 320)),
                "nodes": .array(filteredNodes.prefix(limit).map { node in
                    .object([
                        "pid": .number(Double(node.pid)),
                        "parent_pid": .number(Double(node.parentPID)),
                        "name": .string(redact(node.name, maximumLength: 160)),
                        "display_name": .string(redact(node.displayName, maximumLength: 160)),
                        "role": .string(node.role.rawValue),
                        "disposition": .string(node.disposition.rawValue),
                        "matched_signature": .string(redact(node.matchedSignature, maximumLength: 120)),
                        "package_hint": node.packageHint.map { .string(redact($0, maximumLength: 160)) } ?? .null,
                        "redacted_command_summary": .string(redact(node.redactedCommandSummary, maximumLength: 240)),
                        "executable_path": node.executablePath.map { .string(redact($0, maximumLength: 260)) } ?? .null,
                        "physical_footprint_bytes": .number(Double(node.physicalFootprintBytes)),
                        "resident_bytes": .number(Double(node.residentBytes)),
                        "cpu_percent": node.cpuPercent.map(JSONValue.number) ?? .null,
                        "age_seconds": .number(node.ageSeconds),
                        "has_controlling_tty": .bool(node.hasControllingTTY),
                        "is_reapable_orphan": .bool(node.isReapableOrphan),
                        "anchor_host_pid": node.anchorHostPID.map { .number(Double($0)) } ?? .null,
                        "anchor_host_name": node.anchorHostName.map { .string(redact($0, maximumLength: 160)) } ?? .null,
                        "launch_agent_label": node.launchAgentLabel.map { .string(Self.sanitize($0, maximumLength: 160)) } ?? .null,
                        "reason": .string(redact(node.reason, maximumLength: 320))
                    ])
                })
            ])

        case "cleannest.listening_ports":
            let portFilter = arguments["port"]?.numberValue.flatMap(Int.init(exactly:))
            let worktreesOnly = arguments["worktrees_only"]?.boolValue ?? false
            let lanOnly = arguments["lan_only"]?.boolValue ?? false
            let limit = requestedLimit ?? 50
            let rawSnapshot = await listeningPortsProvider()
            let snapshot = rawSnapshot.redactedForExternalExport(homeDirectory: homeDirectory)
            let filteredEntries = snapshot.entries.filter { entry in
                if let portFilter, entry.port != portFilter { return false }
                if worktreesOnly, !entry.isGitWorktree { return false }
                if lanOnly, !entry.isExposedToLAN { return false }
                return true
            }
            let filteredConflicts = snapshot.conflictGroups.filter { group in
                if let portFilter, group.port != portFilter { return false }
                return true
            }
            return .object([
                "captured_at": .string(Self.iso8601(snapshot.capturedAt)),
                "read_only": .bool(true),
                "inspected_process_count": .number(Double(snapshot.inspectedProcessCount)),
                "total_count": .number(Double(filteredEntries.count)),
                "unique_port_count": .number(Double(Set(filteredEntries.map(\.port)).count)),
                "lan_exposed_count": .number(Double(filteredEntries.filter(\.isExposedToLAN).count)),
                "git_worktree_count": .number(Double(filteredEntries.filter(\.isGitWorktree).count)),
                "conflict_count": .number(Double(filteredConflicts.count)),
                "diagnostic": .string(redact(snapshot.diagnostic, maximumLength: 320)),
                "entries": .array(filteredEntries.prefix(limit).map { entry in
                    let scopeName: String
                    switch entry.bindingScope {
                    case .loopback: scopeName = "loopback"
                    case .allInterfaces: scopeName = "all_interfaces"
                    case .specificInterface: scopeName = "specific_interface"
                    }
                    let gitValue: JSONValue
                    if let git = entry.gitAttribution {
                        gitValue = .object([
                            "repo_name": .string(Self.sanitize(git.repoName, maximumLength: 160)),
                            "branch": git.displayBranchLabel.map { .string(Self.sanitize($0, maximumLength: 160)) } ?? .null,
                            "is_worktree": .bool(git.isWorktree),
                            "worktree_name": git.worktreeName.map { .string(Self.sanitize($0, maximumLength: 160)) } ?? .null,
                            "root_path": .string(redact(git.redactedRootPath, maximumLength: 260)),
                            "agent_hint": git.agentHint.map { .string(Self.sanitize($0, maximumLength: 80)) } ?? .null
                        ])
                    } else {
                        gitValue = .null
                    }
                    return .object([
                        "port": .number(Double(entry.port)),
                        "bind_address": .string(Self.sanitize(entry.bindAddress, maximumLength: 80)),
                        "address_family": .string(entry.addressFamily.rawValue),
                        "binding_scope": .string(scopeName),
                        "is_exposed_to_lan": .bool(entry.isExposedToLAN),
                        "is_common_dev_port": .bool(entry.isCommonDevPort),
                        "service_hint": entry.serviceHint.map { .string(Self.sanitize($0, maximumLength: 120)) } ?? .null,
                        "loopback_url": entry.loopbackURLString.map { .string(Self.sanitize($0, maximumLength: 120)) } ?? .null,
                        "pid": .number(Double(entry.pid)),
                        "process_name": .string(Self.sanitize(entry.processName, maximumLength: 160)),
                        "executable_path": entry.redactedExecutablePath.map { .string(redact($0, maximumLength: 260)) } ?? .null,
                        "working_directory": entry.redactedWorkingDirectory.map { .string(redact($0, maximumLength: 260)) } ?? .null,
                        "git_attribution": gitValue
                    ])
                }),
                "conflicts": .array(filteredConflicts.prefix(limit).map { group in
                    .object([
                        "port": .number(Double(group.port)),
                        "process_count": .number(Double(group.processCount)),
                        "pids": .array(group.distinctProcessIDs.map { .number(Double($0)) }),
                        "involves_multiple_worktrees": .bool(group.involvesMultipleWorktrees),
                        "has_mixed_exposure": .bool(group.hasMixedExposure),
                        "summary": .string(Self.sanitize(group.summary, maximumLength: 240))
                    ])
                })
            ])

        case "cleannest.memory_sandbox":
            let snapshot = await memorySandboxProvider()
            let telemetry = await liveThermalTelemetry()
            return .object([
                "captured_at": .string(Self.iso8601(snapshot.capturedAt)),
                "read_only": .bool(true),
                "total_physical_bytes": .number(Double(snapshot.totalPhysicalBytes)),
                "total_used_bytes": .number(Double(snapshot.totalUsedBytes)),
                "used_percent": .number(snapshot.usedPercent),
                "wired_bytes": .number(Double(snapshot.wiredBytes)),
                "compressed_bytes": .number(Double(snapshot.compressedBytes)),
                "swap_used_bytes": .number(Double(snapshot.swapUsedBytes)),
                "swap_total_bytes": .number(Double(snapshot.swapTotalBytes)),
                "pressure_level": .string(snapshot.pressureLevel.rawValue),
                "safety_reserve_bytes": .number(Double(snapshot.safetyReserveBytes)),
                "safe_model_headroom_bytes": .number(Double(snapshot.safeModelHeadroomBytes)),
                "headroom_if_models_unloaded_bytes": .number(Double(snapshot.headroomIfModelsUnloadedBytes)),
                "highest_comfortable_tier": snapshot.highestComfortableTier.map { .string($0.rawValue) } ?? .null,
                "highest_comfortable_tier_if_unloaded": snapshot.highestComfortableTierIfUnloaded.map { .string($0.rawValue) } ?? .null,
                "buckets": .array(snapshot.buckets.map { bucket in
                    .object([
                        "kind": .string(bucket.kind.rawValue),
                        "display_name": .string(bucket.kind.displayName),
                        "bytes": .number(Double(bucket.bytes)),
                        "share_of_total": .number(bucket.shareOfTotal),
                        "process_count": .number(Double(bucket.processCount))
                    ])
                }),
                "model_fit_assessments": .array(snapshot.modelFitAssessments.map { assessment in
                    .object([
                        "tier": .string(assessment.tier.rawValue),
                        "display_name": .string(assessment.tier.displayName),
                        "required_bytes": .number(Double(assessment.requiredBytes)),
                        "current_verdict": .string(assessment.currentVerdict.rawValue),
                        "verdict_if_models_unloaded": .string(assessment.verdictIfModelsUnloaded.rawValue)
                    ])
                }),
                "power_telemetry": telemetry.power.jsonValue,
                "cpu_cluster_frequencies": telemetry.clusters?.jsonValue ?? .null,
                "thermal_throttle_attribution": telemetry.attribution.jsonValue,
                "thermal_series": telemetry.series.jsonValue
            ])

        case "cleannest.dev_doctor":
            let limit = requestedLimit ?? 30
            let report = await devDoctorProvider()
            let battery = report.hardwareLongevity.battery
            let storage = report.hardwareLongevity.storage
            let arch = report.architectureAudit
            let toolchain = report.toolchainHealth
            return .object([
                "captured_at": .string(Self.iso8601(report.capturedAt)),
                "read_only": .bool(true),
                "health_score": .number(Double(report.healthScore)),
                "recommendations": .array(report.recommendations.prefix(limit).map {
                    .string(redact($0, maximumLength: 280))
                }),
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
                        "source_detail": .string(Self.sanitize(battery.sourceDetail, maximumLength: 240))
                    ]),
                    "storage": .object([
                        "status": .string(storage.status.rawValue),
                        "media_name": storage.mediaName.map { .string(Self.sanitize($0, maximumLength: 160)) } ?? .null,
                        "percentage_used": storage.percentageUsed.map { .number(Double($0)) } ?? .null,
                        "data_read_bytes": storage.dataReadBytes.map { .number(Double($0)) } ?? .null,
                        "data_written_bytes": storage.dataWrittenBytes.map { .number(Double($0)) } ?? .null,
                        "source_detail": .string(Self.sanitize(storage.sourceDetail, maximumLength: 240))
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
                    "intel_only_apps": .array(arch.intelOnlyApps.prefix(limit).map { finding in
                        .object([
                            "name": .string(Self.sanitize(finding.name, maximumLength: 160)),
                            "path": .string(redact(finding.path, maximumLength: 260)),
                            "bundle_identifier": finding.bundleIdentifier.map { .string(Self.sanitize($0, maximumLength: 160)) } ?? .null,
                            "architecture": .string(finding.architecture.rawValue)
                        ])
                    }),
                    "intel_only_cli_binaries": .array(arch.intelOnlyCLIBinaries.prefix(limit).map { finding in
                        .object([
                            "name": .string(Self.sanitize(finding.name, maximumLength: 160)),
                            "path": .string(redact(finding.path, maximumLength: 260)),
                            "architecture": .string(finding.architecture.rawValue)
                        ])
                    }),
                    "running_rosetta_processes": .array(arch.runningRosettaProcesses.prefix(limit).map { proc in
                        .object([
                            "pid": .number(Double(proc.pid)),
                            "name": .string(Self.sanitize(proc.name, maximumLength: 160)),
                            "executable_path": proc.executablePath.map { .string(redact($0, maximumLength: 260)) } ?? .null,
                            "is_system_builtin": .bool(proc.isSystemBuiltinTranslation)
                        ])
                    })
                ]),
                "launch_agents": .object([
                    "total_count": .number(Double(report.launchAgents.count)),
                    "orphaned_user_count": .number(Double(report.orphanedUserLaunchAgents.count)),
                    "orphaned_system_count": .number(Double(report.orphanedSystemLaunchAgents.count)),
                    "invalid_count": .number(Double(report.invalidLaunchAgents.count)),
                    "entries": .array(report.launchAgents.prefix(limit).map { entry in
                        .object([
                            "label": .string(Self.sanitize(entry.label, maximumLength: 180)),
                            "plist_path": .string(redact(entry.plistPath, maximumLength: 260)),
                            "scope": .string(entry.scope.rawValue),
                            "status": .string(entry.status.rawValue),
                            "program_path": entry.programPath.map { .string(redact($0, maximumLength: 260)) } ?? .null,
                            "program_exists": .bool(entry.programExists),
                            "run_at_load": .bool(entry.runAtLoad),
                            "keep_alive": .bool(entry.keepAlive),
                            "signing_team_id": entry.signingTeamID.map { .string(Self.sanitize($0, maximumLength: 40)) } ?? .null,
                            "detail": .string(redact(entry.detail, maximumLength: 260))
                        ])
                    })
                ]),
                "launch_agent_deep_audit": CleanNestADEJSONEncoder(homeDirectory: homeDirectory)
                    .launchAgentDeepAuditJSON(report.launchAgentDeepAudit, limit: limit),
                "toolchain_health": .object([
                    "is_xcode_clt_installed": .bool(toolchain.isXcodeCLTInstalled),
                    "xcode_clt_path": toolchain.xcodeCLTPath.map { .string(redact($0, maximumLength: 260)) } ?? .null,
                    "has_apple_silicon_path_order_conflict": .bool(toolchain.hasAppleSiliconPathOrderConflict),
                    "path_order_detail": toolchain.pathOrderDetail.map { .string(redact($0, maximumLength: 260)) } ?? .null,
                    "issue_count": .number(Double(toolchain.issueCount)),
                    "command_shadows": .array(toolchain.commandShadows.prefix(limit).map { shadow in
                        .object([
                            "command": .string(Self.sanitize(shadow.command, maximumLength: 80)),
                            "active_path": .string(redact(shadow.activePath, maximumLength: 260)),
                            "shadowed_paths": .array(shadow.shadowedPaths.map { .string(redact($0, maximumLength: 260)) }),
                            "is_suspicious_order": .bool(shadow.isSuspiciousOrder),
                            "detail": .string(redact(shadow.detail, maximumLength: 260))
                        ])
                    }),
                    "broken_symlinks": .array(toolchain.brokenSymlinks.prefix(limit).map { broken in
                        .object([
                            "directory": .string(redact(broken.directory, maximumLength: 260)),
                            "symlink_path": .string(redact(broken.symlinkPath, maximumLength: 260)),
                            "target_path": .string(redact(broken.targetPath, maximumLength: 260)),
                            "reason": .string(redact(broken.reason, maximumLength: 200))
                        ])
                    })
                ])
            ])

        case "cleannest.container_simulator_audit":
            let limit = requestedLimit ?? 12
            let raw = await containerSimulatorProvider()
            let snapshot = raw.redactedForExternalExport(homeDirectory: homeDirectory)
            let docker = snapshot.dockerDaemon
            let sim = snapshot.simulator
            return .object([
                "captured_at": .string(Self.iso8601(snapshot.capturedAt)),
                "read_only": .bool(true),
                "total_virtual_disk_allocated_bytes": .number(Double(snapshot.totalVirtualDiskAllocatedBytes)),
                "total_virtual_disk_logical_bytes": .number(Double(snapshot.totalVirtualDiskLogicalBytes)),
                "total_safe_reclaimable_bytes": .number(Double(snapshot.totalSafeReclaimableBytes)),
                "virtual_disks": .array(snapshot.virtualDisks.map { disk in
                    .object([
                        "engine": .string(disk.engine.rawValue),
                        "display_name": .string(disk.engine.displayName),
                        "path": .string(redact(disk.path, maximumLength: 260)),
                        "exists": .bool(disk.exists),
                        "allocated_bytes": .number(Double(disk.allocatedBytes)),
                        "logical_bytes": .number(Double(disk.logicalBytes)),
                        "sparse_overhead_bytes": .number(Double(disk.sparseOverheadBytes)),
                        "file_count": .number(Double(disk.fileCount))
                    ])
                }),
                "docker_daemon": .object([
                    "status": .string(docker.status.rawValue),
                    "executable_path": docker.executablePath.map { .string(redact($0, maximumLength: 260)) } ?? .null,
                    "running_container_count": .number(Double(docker.runningContainerCount)),
                    "dangling_image_count": .number(Double(docker.danglingImageCount)),
                    "dangling_image_bytes": .number(Double(docker.danglingImageBytes)),
                    "build_cache_reclaimable_bytes": .number(Double(docker.buildCacheReclaimableBytes)),
                    "diagnostic": .string(redact(docker.diagnostic, maximumLength: 280)),
                    "categories": .array(docker.categories.map { cat in
                        .object([
                            "kind": .string(Self.sanitize(cat.kind, maximumLength: 80)),
                            "total_count": .number(Double(cat.totalCount)),
                            "active_count": .number(Double(cat.activeCount)),
                            "size_text": .string(Self.sanitize(cat.sizeText, maximumLength: 60)),
                            "reclaimable_text": .string(Self.sanitize(cat.reclaimableText, maximumLength: 80)),
                            "estimated_reclaimable_bytes": .number(Double(cat.estimatedReclaimableBytes)),
                            "is_read_only_protected": .bool(cat.isReadOnlyProtected)
                        ])
                    })
                ]),
                "simulator": .object([
                    "simctl_executable_path": sim.simctlExecutablePath.map { .string(redact($0, maximumLength: 260)) } ?? .null,
                    "total_device_count": .number(Double(sim.totalDeviceCount)),
                    "booted_device_count": .number(Double(sim.bootedDeviceCount)),
                    "unavailable_device_count": .number(Double(sim.unavailableDeviceCount)),
                    "unavailable_shutdown_count": .number(Double(sim.unavailableShutdownCount)),
                    "unavailable_bytes": .number(Double(sim.unavailableBytes)),
                    "available_devices_bytes": .number(Double(sim.availableDevicesBytes)),
                    "core_simulator_cache_path": .string(redact(sim.coreSimulatorCachePath, maximumLength: 260)),
                    "core_simulator_cache_bytes": .number(Double(sim.coreSimulatorCacheBytes)),
                    "can_delete_unavailable_devices": .bool(sim.canDeleteUnavailableDevices),
                    "can_trash_core_simulator_caches": .bool(sim.canTrashCoreSimulatorCaches),
                    "runtime_total_bytes": .number(Double(sim.runtimeTotalBytes)),
                    "runtime_deletable_bytes": .number(Double(sim.runtimeDeletableBytes)),
                    "diagnostic": .string(redact(sim.diagnostic, maximumLength: 280)),
                    "top_devices": .array(sim.topDevices.prefix(limit).map { dev in
                        .object([
                            "id": .string(Self.sanitize(dev.id, maximumLength: 40)),
                            "name": .string(Self.sanitize(dev.name, maximumLength: 160)),
                            "runtime": .string(Self.sanitize(dev.runtimeDisplayName, maximumLength: 120)),
                            "state": .string(Self.sanitize(dev.state, maximumLength: 40)),
                            "is_available": .bool(dev.isAvailable),
                            "data_bytes": .number(Double(dev.dataBytes)),
                            "data_path": dev.dataPath.map { .string(redact($0, maximumLength: 260)) } ?? .null
                        ])
                    }),
                    "runtimes": .array(sim.runtimes.prefix(limit).map { rt in
                        .object([
                            "identifier": .string(Self.sanitize(rt.identifier, maximumLength: 160)),
                            "name": .string(Self.sanitize(rt.name, maximumLength: 120)),
                            "build": .string(Self.sanitize(rt.build, maximumLength: 60)),
                            "size_bytes": .number(Double(rt.sizeBytes)),
                            "state": .string(Self.sanitize(rt.state, maximumLength: 60)),
                            "deletable": .bool(rt.deletable)
                        ])
                    })
                ])
            ])

        case "cleannest.space_advisor_report":
            let limit = requestedLimit ?? 25
            let report = await spaceAdvisorProvider()
            return CleanNestADEJSONEncoder(homeDirectory: homeDirectory).advisorJSON(report, limit: limit)

        case "cleannest.ade_context_tax":
            let limit = requestedLimit ?? 20
            let report = await adeContextTaxProvider()
            return CleanNestADEJSONEncoder(homeDirectory: homeDirectory).adeContextTaxJSON(report, limit: limit)

        case "cleannest.ci_workflow_audit":
            let limit = requestedLimit ?? 20
            let report = await ciWorkflowAuditProvider()
            return CleanNestADEJSONEncoder(homeDirectory: homeDirectory).ciWorkflowAuditJSON(report, limit: limit)

        default:
            throw MCPDataError.invalidArgument("未知工具。")
        }
    }

    private func liveThermalTelemetry() async -> (
        power: SystemPowerFlowSnapshot,
        clusters: CPUClusterFrequencySnapshot?,
        attribution: ThermalThrottleAttribution,
        series: ThermalSeriesSlice
    ) {
        let monitor: NativeSystemMonitor
        if let thermalMonitor {
            monitor = thermalMonitor
        } else {
            monitor = NativeSystemMonitor()
            thermalMonitor = monitor
        }
        await monitor.setClusterFrequencySamplingEnabled(true)
        async let runtimeTask = localModelRuntimeProvider()
        _ = await monitor.sample()
        try? await Task.sleep(for: .milliseconds(150))
        let sample = await monitor.sample()
        let runtime = await runtimeTask
        let activeCount = runtime.instances.filter {
            $0.phase == .runningHealthy || $0.phase == .runningUnverified
        }.count
        let series = await monitor.thermalSeries(window: .tenMinutes, now: sample.sampledAt)
        return (
            sample.powerFlow,
            sample.clusterFrequencies,
            ThermalThrottleAttribution.make(
                thermalState: sample.thermalState,
                activeLocalInferenceCount: activeCount
            ),
            series
        )
    }

    private func redact(_ value: String, maximumLength: Int) -> String {
        var text = value
        let baseVariants = [
            homeDirectory.standardizedFileURL.path,
            homeDirectory.standardizedFileURL.resolvingSymlinksInPath().path,
            FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path,
            FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.resolvingSymlinksInPath().path
        ]
        var homeVariants = Set<String>()
        for raw in baseVariants {
            var item = raw
            while item.count > 1 && item.hasSuffix("/") {
                item.removeLast()
            }
            guard !item.isEmpty, item != "/" else { continue }
            homeVariants.insert(item)
            if item.hasPrefix("/private/") {
                let stripped = String(item.dropFirst("/private".count))
                if !stripped.isEmpty && stripped != "/" {
                    homeVariants.insert(stripped)
                }
            } else if item.hasPrefix("/var/") || item == "/var"
                || item.hasPrefix("/tmp/") || item == "/tmp"
                || item.hasPrefix("/Users/") {
                homeVariants.insert("/private" + item)
            }
        }
        for variant in homeVariants.sorted(by: { $0.count > $1.count }) {
            text = text.replacingOccurrences(of: variant, with: "~")
        }
        return Self.sanitize(text, maximumLength: maximumLength)
    }

    private func discoverResult() -> JSONValue {
        .object([
            "resultType": .string("complete"),
            "supportedVersions": .array([.string(Self.modernProtocolVersion)]),
            "capabilities": .object(["tools": .object(["listChanged": .bool(false)])]),
            "instructions": .string(effectiveInstructions),
            "ttlMs": .number(3_600_000),
            "cacheScope": .string("public")
        ])
    }

    private var effectiveInstructions: String {
        proBrokerClient != nil ? Self.proEnabledInstructions : Self.instructions
    }

    private func toolResult(_ output: JSONValue, modern: Bool) -> JSONValue {
        var result: [String: JSONValue] = [
            "content": .array([.object(["type": .string("text"), "text": .string(Self.pretty(output))])]),
            "structuredContent": output,
            "isError": .bool(false)
        ]
        if modern { result["resultType"] = .string("complete") }
        return .object(result)
    }

    private func toolErrorResult(_ message: String, modern: Bool) -> JSONValue {
        var result: [String: JSONValue] = [
            "content": .array([.object(["type": .string("text"), "text": .string(message)])]),
            "isError": .bool(true)
        ]
        if modern { result["resultType"] = .string("complete") }
        return .object(result)
    }

    private func success(id: JSONValue, result: JSONValue, modern: Bool) -> JSONValue {
        let resultWithIdentity: JSONValue
        if modern, case .object(var object) = result {
            object["_meta"] = .object([
                "io.modelcontextprotocol/serverInfo": .object([
                    "name": .string("CleanNest"),
                    "version": .string(CleanNestVersion.current)
                ])
            ])
            resultWithIdentity = .object(object)
        } else {
            resultWithIdentity = result
        }
        return .object(["jsonrpc": .string("2.0"), "id": id, "result": resultWithIdentity])
    }

    private func error(id: JSONValue, code: Int, message: String) -> JSONValue {
        .object([
            "jsonrpc": .string("2.0"),
            "id": id,
            "error": .object(["code": .number(Double(code)), "message": .string(message)])
        ])
    }

    private func notInitialized(id: JSONValue) -> JSONValue {
        error(id: id, code: -32002, message: "Server is not initialized or request metadata is missing")
    }

    private static let iso8601Lock = NSLock()
    private static let iso8601Formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private static let compactEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()
    private static let prettyEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()
    private static let iso8601ValueEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()
    private static let sharedDecoder = JSONDecoder()

    private func encode(_ value: JSONValue) -> Data? {
        Self.iso8601Lock.lock()
        defer { Self.iso8601Lock.unlock() }
        do {
            return try Self.compactEncoder.encode(value)
        } catch {
            let failure = self.error(id: value.objectValue?["id"] ?? .null, code: -32603, message: "Internal error")
            return try? Self.compactEncoder.encode(failure)
        }
    }

    private static func metricObject(_ sample: MetricSample) -> JSONValue {
        .object([
            "sampled_at": .string(iso8601(sample.sampledAt)),
            "health_score": sample.healthScore.map { .number(Double($0)) } ?? .null,
            "cpu_usage_percent": sample.cpuUsage.map(JSONValue.number) ?? .null,
            "memory_used_percent": sample.memoryUsedPercent.map(JSONValue.number) ?? .null,
            "memory_pressure": .string(sample.memoryPressureLevel.rawValue),
            "memory_used_bytes": sample.memoryUsedBytes.map { .number(Double($0)) } ?? .null,
            "memory_available_bytes": sample.memoryAvailableBytes.map { .number(Double($0)) } ?? .null,
            "memory_compressed_bytes": sample.memoryCompressedBytes.map { .number(Double($0)) } ?? .null,
            "memory_swap_used_bytes": sample.memorySwapUsedBytes.map { .number(Double($0)) } ?? .null,
            "disk_used_percent": sample.diskUsedPercent.map(JSONValue.number) ?? .null,
            "disk_free_bytes": sample.diskFreeBytes.map { .number(Double($0)) } ?? .null,
            "battery_level_percent": sample.batteryLevel.map(JSONValue.number) ?? .null,
            "temperature_celsius": sample.temperatureCelsius.map(JSONValue.number) ?? .null,
            "process_count": sample.processCount.map { .number(Double($0)) } ?? .null
        ])
    }

    private static func encodedJSONValue<T: Encodable>(_ value: T) throws -> JSONValue {
        iso8601Lock.lock()
        let data: Data
        do {
            data = try iso8601ValueEncoder.encode(value)
            let decoded = try sharedDecoder.decode(JSONValue.self, from: data)
            iso8601Lock.unlock()
            return decoded
        } catch {
            iso8601Lock.unlock()
            throw error
        }
    }

    static func diskEvidenceRootExists(rootHint: String, homeDirectory: URL) -> Bool? {
        guard let resolved = resolveHintPath(rootHint, homeDirectory: homeDirectory) else { return nil }
        return lstatExists(atPath: resolved)
    }

    private static func freshnessFields(
        capturedAt: Date,
        ttlSeconds: TimeInterval,
        source: String,
        now: Date = Date()
    ) -> [String: JSONValue] {
        let elapsed = max(0, now.timeIntervalSince(capturedAt))
        let staleSeconds = Int(floor(elapsed))
        let isStale = source != "live_scan" && elapsed > ttlSeconds
        return [
            "captured_at": .string(iso8601(capturedAt)),
            "stale_seconds": .number(Double(staleSeconds)),
            "is_stale": .bool(isStale),
            "source": .string(source)
        ]
    }

    private static func resolveHintPath(_ raw: String, homeDirectory: URL) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed == "~" {
            return homeDirectory.standardizedFileURL.path
        }
        if trimmed.hasPrefix("~/") {
            let relative = String(trimmed.dropFirst(2))
            guard !relative.isEmpty, !relative.split(separator: "/").contains("..") else { return nil }
            return homeDirectory.appendingPathComponent(relative).standardizedFileURL.path
        }
        if trimmed.hasPrefix("/") {
            guard !trimmed.split(separator: "/").contains("..") else { return nil }
            return URL(fileURLWithPath: trimmed).standardizedFileURL.path
        }
        return nil
    }

    private static func resolveDiskEvidenceEntryPath(
        _ relativeHint: String,
        rootPath: String?,
        homeDirectory: URL
    ) -> String? {
        if let direct = resolveHintPath(relativeHint, homeDirectory: homeDirectory) {
            return direct
        }
        let trimmed = relativeHint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let rootPath, !trimmed.isEmpty, !trimmed.split(separator: "/").contains("..") else {
            return nil
        }
        return URL(fileURLWithPath: rootPath).appendingPathComponent(trimmed).standardizedFileURL.path
    }

    private static func lstatExists(atPath path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0
    }

    private static func validateLocalModelEntries(
        _ entries: [LocalModelStorageEntry],
        homeDirectory: URL
    ) -> (validatedAny: Bool, hasMissingEntry: Bool) {
        var validatedAny = false
        for entry in entries {
            let resolvedPath = entry.locationPath ?? resolveHintPath(entry.displayLocation, homeDirectory: homeDirectory)
            guard let resolvedPath else { continue }
            validatedAny = true
            if !lstatExists(atPath: resolvedPath) {
                return (true, true)
            }
        }
        return (validatedAny, false)
    }

    private static func validateCleanupPreviewItems(
        _ items: [CleanupPreviewItem],
        homeDirectory: URL
    ) -> (validatedAny: Bool, hasMissingEntry: Bool) {
        var validatedAny = false
        for item in items {
            guard let resolvedPath = resolveHintPath(item.pathHint, homeDirectory: homeDirectory) else { continue }
            validatedAny = true
            if !lstatExists(atPath: resolvedPath) {
                return (true, true)
            }
        }
        return (validatedAny, false)
    }

    private static func pretty(_ value: JSONValue) -> String {
        iso8601Lock.lock()
        let data = try? prettyEncoder.encode(value)
        iso8601Lock.unlock()
        guard let data, let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    private static func sanitize(_ value: String, maximumLength: Int) -> String {
        let clean = CleanNestText.stripControlCharacters(value[...], keepingNewlines: true)
        return String(clean.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines).prefix(maximumLength))
    }

    private static func iso8601(_ date: Date) -> String {
        iso8601Lock.lock()
        defer { iso8601Lock.unlock() }
        return iso8601Formatter.string(from: date)
    }

    public static let toolDescriptors: [ReadOnlyMCPToolDescriptor] = [
        .init(
            name: "cleannest.server_status",
            title: "CleanNest data status",
            description: "Reports which local CleanNest read-only data stores currently exist.",
            category: .serviceAndMonitoring,
            properties: [:]
        ),
        .init(
            name: "cleannest.latest_snapshot",
            title: "Latest Mac health snapshot",
            description: "Returns the latest locally persisted CPU, memory, disk, battery, temperature, and process-count sample.",
            category: .serviceAndMonitoring,
            properties: [:]
        ),
        .init(
            name: "cleannest.metric_history",
            title: "Mac metric history",
            description: "Returns bounded local metric history for one hour, day, week, or month.",
            category: .serviceAndMonitoring,
            properties: [
                "range": .object(["type": .string("string"), "enum": .array([.string("hour"), .string("day"), .string("week"), .string("month")])]),
                "limit": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(2_000)])
            ]
        ),
        .init(
            name: "cleannest.top_processes",
            title: "Top memory processes",
            description: "Samples up to 20 local processes by physical memory footprint without exposing command-line arguments or executable paths.",
            category: .serviceAndMonitoring,
            properties: ["limit": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(20)])]
        ),
        .init(
            name: "cleannest.disk_evidence",
            title: "Last disk evidence report",
            description: "Returns the latest redacted, metadata-only disk evidence generated explicitly in the CleanNest app with lstat liveness validation and freshness metadata.",
            category: .storageAndLedger,
            properties: [
                "limit": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(32)]),
                "fresh": .object(["type": .string("boolean")])
            ]
        ),
        .init(
            name: "cleannest.cleanup_preview",
            title: "Last cleanup preview",
            description: "Returns the last tokenized cleanup candidate preview with automatic lstat liveness and 15-minute TTL fallback to a bounded live scan. It never performs cleanup or changes selection.",
            category: .storageAndLedger,
            properties: [
                "limit": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(64)]),
                "fresh": .object(["type": .string("boolean")])
            ]
        ),
        .init(
            name: "cleannest.activity_log",
            title: "CleanNest activity log",
            description: "Returns bounded local audit records with the home-directory path redacted.",
            category: .storageAndLedger,
            properties: ["limit": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(50)])]
        ),
        .init(
            name: "cleannest.local_models",
            title: "Local model storage ledger",
            description: "Returns a bounded, home-redacted disk ledger across Ollama, Hugging Face, LM Studio, and MLX models. Persisted snapshots are validated via lstat and a 15-minute TTL before falling back to a bounded live scan; pass fresh=true to force live scanning.",
            category: .modelsAndDeveloper,
            properties: [
                "limit": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(32)]),
                "fresh": .object(["type": .string("boolean")])
            ]
        ),
        .init(
            name: "cleannest.system_data_summary",
            title: "System data developer storage summary",
            description: "Returns bounded allocated sizes across curated developer caches, package stores, simulators, and model roots without triggering TCC prompts, refreshing automatically after 1 hour or when fresh=true.",
            category: .storageAndLedger,
            properties: [
                "limit": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(40)]),
                "fresh": .object(["type": .string("boolean")])
            ]
        ),
        .init(
            name: "cleannest.agent_process_tree",
            title: "Agent and MCP process topology",
            description: "Returns redacted read-only Agent host, MCP server, worker, and headless browser process topology with active-attached, managed-service, and orphaned-candidate states. Never terminates processes.",
            category: .modelsAndDeveloper,
            properties: [
                "limit": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(100)]),
                "orphans_only": .object(["type": .string("boolean")])
            ]
        ),
        .init(
            name: "cleannest.listening_ports",
            title: "Local listening TCP ports and Git worktrees",
            description: "Returns redacted read-only current-user listening TCP ports, LAN-exposure status, port conflict groups, and reverse-attributed Git repositories or worktrees.",
            category: .modelsAndDeveloper,
            properties: [
                "port": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(65_535)]),
                "worktrees_only": .object(["type": .string("boolean")]),
                "lan_only": .object(["type": .string("boolean")]),
                "limit": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(100)])
            ]
        ),
        .init(
            name: "cleannest.memory_sandbox",
            title: "Unified memory 5-bucket sandbox and model fit",
            description: "Returns mutually exclusive 5-bucket Apple Silicon unified memory attribution and Q4 local model fit headroom, plus read-only power flow, CPU cluster frequencies, thermal throttle attribution, and the current 10-minute temperature series. Missing sensors are null.",
            category: .serviceAndMonitoring,
            properties: [:]
        ),
        .init(
            name: "cleannest.dev_doctor",
            title: "Mac dev environment and hardware longevity doctor",
            description: "Returns redacted read-only battery and NVMe S.M.A.R.T. longevity, Mach-O Rosetta 2 architecture audit, LaunchAgents status and launch_agent_deep_audit, Xcode CLT, PATH order shadows, and broken symlinks.",
            category: .modelsAndDeveloper,
            properties: [
                "limit": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(100)])
            ]
        ),
        .init(
            name: "cleannest.container_simulator_audit",
            title: "Container virtual disks and Xcode Simulator audit",
            description: "Returns redacted read-only container virtual disk footprints (APFS physical blocks vs sparse logical size across Docker Desktop, OrbStack, Colima, and Lima), Docker daemon storage breakdown with volume read-only protection, and Xcode CoreSimulator device/runtime/cache metrics.",
            category: .storageAndLedger,
            properties: [
                "limit": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(25)])
            ]
        ),
        .init(
            name: "cleannest.space_advisor_report",
            title: "7-dimension plain-language space-saving advisor",
            description: "Returns a strictly read-only, home-redacted 7-dimension Space-Saving Advisor report across system/dev caches, hidden space traps (code_sign_clone, .turbo/.next, uninstalled App Support leftovers), container virtual disks, Xcode simulators, AI agent caches, and local LLM weights without modifying any files.",
            category: .storageAndLedger,
            properties: [
                "limit": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(50)])
            ]
        ),
        .init(
            name: "cleannest.ade_context_tax",
            title: "ADE prompt-context tax radar",
            description: "Returns redacted read-only byte counts and approximate token estimates for always-loaded agent instruction files (Claude Code, Codex, Gemini, Pi, Orca bot SOUL/MEMORY), oversized skill frontmatter, and hard-copy skill drift. Never returns file contents.",
            category: .modelsAndDeveloper,
            properties: [
                "limit": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(50)])
            ]
        ),
        .init(
            name: "cleannest.ci_workflow_audit",
            title: "Local CI workflow waste audit",
            description: "Returns a redacted read-only audit of GitHub Actions workflows in user-authorized local Git repositories, flagging pull_request/push workflows without path filtering or without concurrency cancellation, with macOS runner cost class. Never reads secrets, never contacts GitHub.",
            category: .modelsAndDeveloper,
            properties: [
                "limit": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(50)])
            ]
        )
    ]

    public static var instructions: String {
        "CleanNest exposes \(toolDescriptors.count) local read-only tools for Mac health, unified memory sandbox, 7-dimension space-saving advisor, Agent/MCP process topology, listening ports & Git worktrees, dev environment & hardware longevity doctor, container virtual disks & Xcode simulators, disk evidence, system-data summaries, local model storage ledgers, cleanup previews, audit history, ADE prompt-context tax, and local CI workflow waste audit. No tool can delete files, stop processes, change settings, or access file contents."
    }

    public static var proEnabledInstructions: String {
        let total = toolDescriptors.count + ProAutopilotMCPToolCatalog.toolDescriptors.count
        return "CleanNest exposes \(total) local MCP tools: \(toolDescriptors.count) permanently free read-only telemetry and storage inspection tools plus \(ProAutopilotMCPToolCatalog.toolDescriptors.count) tokenized Pro Autopilot tools (cleannest.pro_discover_candidates, cleannest.pro_submit_plan, cleannest.pro_plan_status, cleannest.pro_undo_transaction, cleannest.pro_manage_preferences). Tokenized Pro tools accept zero raw file paths, PIDs, or shell commands and route exclusively over a local signature-verified Unix Domain Socket to CleanNest.app with fail-closed safety gates and native Tier 1 approval."
    }

    public static let toolNames: Set<String> = Set(toolDescriptors.map(\.name))

    private static let tools: [JSONValue] = toolDescriptors.map { descriptor in
        tool(
            name: descriptor.name,
            title: descriptor.title,
            description: descriptor.description,
            properties: descriptor.properties
        )
    }

    private static func tool(
        name: String,
        title: String,
        description: String,
        properties: [String: JSONValue]
    ) -> JSONValue {
        .object([
            "name": .string(name),
            "title": .string(title),
            "description": .string(description),
            "inputSchema": .object([
                "$schema": .string("https://json-schema.org/draft/2020-12/schema"),
                "type": .string("object"),
                "properties": .object(properties),
                "additionalProperties": .bool(false)
            ]),
            "outputSchema": .object(["type": .string("object")]),
            "annotations": .object([
                "readOnlyHint": .bool(true),
                "destructiveHint": .bool(false),
                "idempotentHint": .bool(true),
                "openWorldHint": .bool(false)
            ])
        ])
    }
}

private enum MCPDataError: LocalizedError {
    case unavailable(String)
    case invalidArgument(String)

    var errorDescription: String? {
        switch self {
        case .unavailable(let message), .invalidArgument(let message): return message
        }
    }
}

public enum MCPClientSnippetTarget: String, CaseIterable, Identifiable, Sendable {
    case claudeDesktopAndCursor
    case claudeCodeCLI
    case codexTOML
    case antigravityAndT3
    case openCodeJSON
    case orcaJSON

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .claudeDesktopAndCursor: return "Claude Desktop / Cursor / Windsurf"
        case .claudeCodeCLI: return "Claude Code CLI"
        case .codexTOML: return "Codex (config.toml)"
        case .antigravityAndT3: return "Antigravity / T3 Code"
        case .openCodeJSON: return "OpenCode (opencode.json)"
        case .orcaJSON: return "Orca (mcp.json)"
        }
    }

    public func snippet(executablePath rawPath: String) -> String {
        let escapedJSON = Self.escapeJSONString(rawPath)
        let escapedShell = Self.escapeDoubleQuotedShell(rawPath)
        switch self {
        case .claudeDesktopAndCursor:
            return """
            {
              "mcpServers": {
                "cleannest": {
                  "command": "\(escapedJSON)"
                }
              }
            }
            """
        case .claudeCodeCLI:
            return "claude mcp add --transport stdio cleannest -- \"\(escapedShell)\""
        case .codexTOML:
            return """
            [mcp_servers.cleannest]
            command = "\(escapedJSON)"
            """
        case .antigravityAndT3:
            return """
            {
              "mcpServers": {
                "cleannest": {
                  "command": "\(escapedJSON)",
                  "args": []
                }
              }
            }
            """
        case .openCodeJSON:
            return """
            {
              "mcp": {
                "cleannest": {
                  "type": "local",
                  "command": ["\(escapedJSON)"]
                }
              }
            }
            """
        case .orcaJSON:
            return """
            {
              "mcpServers": {
                "cleannest": {
                  "command": "\(escapedJSON)"
                }
              }
            }
            """
        }
    }

    private static func escapeJSONString(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func escapeDoubleQuotedShell(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "$", with: "\\$")
            .replacingOccurrences(of: "`", with: "\\`")
    }
}

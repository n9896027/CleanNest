import Darwin
import Foundation

public enum LocalModelPlatform: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case omlx
    case mlxLM
    case mlxServe
    case ollama
    case lmStudio
    case llamaCPP
    case openAICompatible

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .omlx: return "oMLX"
        case .mlxLM: return "MLX-LM Server"
        case .mlxServe: return "MLX Serve"
        case .ollama: return "Ollama"
        case .lmStudio: return "LM Studio"
        case .llamaCPP: return "llama.cpp"
        case .openAICompatible: return "OpenAI 兼容服务"
        }
    }

    public var shortName: String {
        switch self {
        case .omlx: return "oMLX"
        case .mlxLM: return "MLX-LM"
        case .mlxServe: return "MLX Serve"
        case .ollama: return "Ollama"
        case .lmStudio: return "LM Studio"
        case .llamaCPP: return "llama.cpp"
        case .openAICompatible: return "兼容服务"
        }
    }
}

public enum LocalModelRuntimePhase: String, Codable, Sendable {
    case unknown
    case discovering
    case stopped
    case runningUnverified
    case runningHealthy
    case failed
}

public enum LocalModelExposure: String, Codable, Sendable {
    case localOnly
    case localNetwork
    case unknown

    public var displayName: String {
        switch self {
        case .localOnly: return "仅本机"
        case .localNetwork: return "局域网可访问"
        case .unknown: return "地址未确认"
        }
    }
}

public enum LocalModelEvidenceKind: String, Codable, CaseIterable, Hashable, Sendable {
    case process
    case supervisor
    case listener
    case platformAPI
    case userConfiguration

    public var displayName: String {
        switch self {
        case .process: return "进程"
        case .supervisor: return "守护服务"
        case .listener: return "监听端口"
        case .platformAPI: return "平台 API"
        case .userConfiguration: return "用户配置"
        }
    }
}

public struct LocalModelListener: Equatable, Hashable, Codable, Sendable {
    public let host: String
    public let port: Int

    public init(host: String, port: Int) {
        self.host = host
        self.port = port
    }

    public var displayAddress: String {
        let visibleHost = host == "*" ? "0.0.0.0" : host
        if visibleHost.contains(":"), !visibleHost.hasPrefix("[") {
            return "[\(visibleHost)]:\(port)"
        }
        return "\(visibleHost):\(port)"
    }

    public var isLoopback: Bool {
        host == "127.0.0.1" || host == "::1" || host == "localhost"
    }

    public var isWildcard: Bool {
        host == "*" || host == "0.0.0.0" || host == "::" || host == "[::]"
    }
}

public struct LocalModelProcessSnapshot: Equatable, Codable, Sendable {
    public let pid: Int32
    public let commandName: String
    public let executablePath: String?
    public let residentMemoryBytes: Int64?
    public let startedAt: Date?
    public let ownerUserID: UInt32?
    public let physicalFootprintBytes: Int64?
    public let parentPID: Int32?
    public let parentCommandName: String?
    public let parentExecutablePath: String?

    public init(
        pid: Int32,
        commandName: String,
        executablePath: String?,
        residentMemoryBytes: Int64?,
        startedAt: Date?,
        ownerUserID: UInt32? = nil,
        physicalFootprintBytes: Int64? = nil,
        parentPID: Int32? = nil,
        parentCommandName: String? = nil,
        parentExecutablePath: String? = nil
    ) {
        self.pid = pid
        self.commandName = commandName
        self.executablePath = executablePath
        self.residentMemoryBytes = residentMemoryBytes
        self.startedAt = startedAt
        self.ownerUserID = ownerUserID
        self.physicalFootprintBytes = physicalFootprintBytes
        self.parentPID = parentPID
        self.parentCommandName = parentCommandName
        self.parentExecutablePath = parentExecutablePath
    }
}

public struct LocalModelRuntimeInstance: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let platform: LocalModelPlatform
    public let phase: LocalModelRuntimePhase
    public let modelIDs: [String]
    public let defaultModelID: String?
    public let modelPaths: [String]
    public let process: LocalModelProcessSnapshot?
    public let supervisor: LocalModelSupervisorSnapshot?
    public let listeners: [LocalModelListener]
    public let exposure: LocalModelExposure
    public let localNetworkAddresses: [String]
    public let evidence: [LocalModelEvidenceKind]
    public let isOwnedByCleanNest: Bool
    public let diagnostic: String
    public let engineMemoryBytes: Int64?
    public let clients: [LocalModelClientConnection]
    public let issues: [LocalModelRuntimeIssue]

    private enum CodingKeys: String, CodingKey {
        case id
        case platform
        case phase
        case modelIDs
        case defaultModelID
        case modelPaths
        case process
        case supervisor
        case listeners
        case exposure
        case localNetworkAddresses
        case evidence
        case isOwnedByCleanNest
        case diagnostic
        case engineMemoryBytes
        case clients
        case issues
    }

    public init(
        id: String,
        platform: LocalModelPlatform,
        phase: LocalModelRuntimePhase,
        modelIDs: [String],
        defaultModelID: String?,
        modelPaths: [String] = [],
        process: LocalModelProcessSnapshot?,
        supervisor: LocalModelSupervisorSnapshot? = nil,
        listeners: [LocalModelListener],
        exposure: LocalModelExposure,
        localNetworkAddresses: [String],
        evidence: [LocalModelEvidenceKind],
        isOwnedByCleanNest: Bool = false,
        diagnostic: String,
        engineMemoryBytes: Int64? = nil,
        clients: [LocalModelClientConnection] = [],
        issues: [LocalModelRuntimeIssue] = []
    ) {
        self.id = id
        self.platform = platform
        self.phase = phase
        self.modelIDs = Self.normalizedModelIDs(modelIDs)
        self.defaultModelID = defaultModelID.flatMap { value in
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        let embeddedPaths = ([defaultModelID].compactMap { $0 } + modelIDs).filter { rawValue in
            let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            return (trimmed as NSString).isAbsolutePath
                || trimmed.hasPrefix("~/")
                || trimmed.lowercased().hasPrefix("file://")
        }
        self.modelPaths = Self.normalizedModelPaths(modelPaths + embeddedPaths)
        self.process = process
        self.supervisor = supervisor
        self.listeners = Array(Set(listeners)).sorted {
            ($0.port, $0.host) < ($1.port, $1.host)
        }
        self.exposure = exposure
        self.localNetworkAddresses = Array(Set(localNetworkAddresses)).sorted()
        self.evidence = LocalModelEvidenceKind.allCases.filter { evidence.contains($0) }
        self.isOwnedByCleanNest = isOwnedByCleanNest
        self.diagnostic = diagnostic
        self.engineMemoryBytes = engineMemoryBytes
        self.clients = clients
            .cnUniqued(on: { "\($0.processID):\($0.endpoint.displayAddress)" })
            .sorted { ($0.commandName, $0.processID) < ($1.commandName, $1.processID) }
        self.issues = issues
            .cnUniqued(on: \.kind)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        platform = try container.decode(LocalModelPlatform.self, forKey: .platform)
        phase = try container.decode(LocalModelRuntimePhase.self, forKey: .phase)
        modelIDs = try container.decode([String].self, forKey: .modelIDs)
        defaultModelID = try container.decodeIfPresent(String.self, forKey: .defaultModelID)
        modelPaths = try container.decodeIfPresent([String].self, forKey: .modelPaths) ?? []
        process = try container.decodeIfPresent(LocalModelProcessSnapshot.self, forKey: .process)
        supervisor = try container.decodeIfPresent(LocalModelSupervisorSnapshot.self, forKey: .supervisor)
        listeners = try container.decode([LocalModelListener].self, forKey: .listeners)
        exposure = try container.decode(LocalModelExposure.self, forKey: .exposure)
        localNetworkAddresses = try container.decode([String].self, forKey: .localNetworkAddresses)
        evidence = try container.decode([LocalModelEvidenceKind].self, forKey: .evidence)
        isOwnedByCleanNest = try container.decode(Bool.self, forKey: .isOwnedByCleanNest)
        diagnostic = try container.decode(String.self, forKey: .diagnostic)
        engineMemoryBytes = try container.decodeIfPresent(Int64.self, forKey: .engineMemoryBytes)
        clients = try container.decodeIfPresent([LocalModelClientConnection].self, forKey: .clients) ?? []
        issues = try container.decodeIfPresent([LocalModelRuntimeIssue].self, forKey: .issues) ?? []
    }

    public var primaryModelID: String? {
        if let defaultModelID,
           let listed = modelIDs.first(where: {
               $0.caseInsensitiveCompare(defaultModelID) == .orderedSame
           }) {
            return listed
        }
        return modelIDs.first
    }

    public var primaryAddress: String? { listeners.first?.displayAddress }

    public var canStopDirectly: Bool {
        isOwnedByCleanNest && process != nil
    }

    public func markingOwned(processID: Int32?) -> Self {
        guard let processID, process?.pid == processID else { return self }
        return Self(
            id: id,
            platform: platform,
            phase: phase,
            modelIDs: modelIDs,
            defaultModelID: defaultModelID,
            modelPaths: modelPaths,
            process: process,
            supervisor: supervisor,
            listeners: listeners,
            exposure: exposure,
            localNetworkAddresses: localNetworkAddresses,
            evidence: evidence,
            isOwnedByCleanNest: true,
            diagnostic: diagnostic,
            engineMemoryBytes: engineMemoryBytes,
            clients: clients,
            issues: issues
        )
    }

    private static func normalizedModelIDs(_ rawValues: [String]) -> [String] {
        var seen = Set<String>()
        return rawValues.compactMap { rawValue in
            let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty,
                  value.count <= 512,
                  !(value as NSString).isAbsolutePath,
                  !value.lowercased().hasPrefix("file://"),
                  value.unicodeScalars.allSatisfy({
                      !CharacterSet.controlCharacters.contains($0)
                  }) else { return nil }
            guard seen.insert(value.lowercased()).inserted else { return nil }
            return value
        }
    }

    private static func normalizedModelPaths(_ rawValues: [String]) -> [String] {
        var seen = Set<String>()
        return rawValues.compactMap { rawValue in
            let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty,
                  value.count <= 1_024,
                  value.unicodeScalars.allSatisfy({
                      !CharacterSet.controlCharacters.contains($0)
                  }) else { return nil }
            guard seen.insert(value).inserted else { return nil }
            return value
        }
    }
}

public struct LocalModelRuntimeSnapshot: Equatable, Codable, Sendable {
    public let capturedAt: Date
    public let instances: [LocalModelRuntimeInstance]
    public let diagnostic: String

    public init(
        capturedAt: Date = Date(),
        instances: [LocalModelRuntimeInstance],
        diagnostic: String
    ) {
        self.capturedAt = capturedAt
        self.instances = instances
        self.diagnostic = diagnostic
    }

    public static let empty = LocalModelRuntimeSnapshot(
        capturedAt: .distantPast,
        instances: [],
        diagnostic: "尚未检查本地模型运行时"
    )

    public var phase: LocalModelRuntimePhase {
        if instances.contains(where: { $0.phase == .runningHealthy }) {
            return .runningHealthy
        }
        if instances.contains(where: { $0.phase == .runningUnverified }) {
            return .runningUnverified
        }
        if instances.contains(where: { $0.phase == .failed }) {
            return .failed
        }
        return .stopped
    }

    public var healthyInstances: [LocalModelRuntimeInstance] {
        instances.filter { $0.phase == .runningHealthy }
    }

    public var primaryInstance: LocalModelRuntimeInstance? {
        healthyInstances.first ?? instances.first
    }

    public func markingOwned(processID: Int32?) -> Self {
        Self(
            capturedAt: capturedAt,
            instances: instances.map { $0.markingOwned(processID: processID) },
            diagnostic: diagnostic
        )
    }
}

public struct LocalModelListenerRecord: Equatable, Sendable {
    public let pid: Int32
    public let commandName: String
    public let listener: LocalModelListener

    public init(pid: Int32, commandName: String, listener: LocalModelListener) {
        self.pid = pid
        self.commandName = commandName
        self.listener = listener
    }
}

public struct LocalModelRuntimeDiscovery: Sendable {
    struct ProcessRecord: Sendable {
        let snapshot: LocalModelProcessSnapshot
        let platform: LocalModelPlatform?
        let modelPaths: [String]
    }

    private struct Candidate: Hashable, Sendable {
        let port: Int
        let processID: Int32?
        let platformHint: LocalModelPlatform?
        let isConfigured: Bool
    }

    private struct APIProbe: Sendable {
        let platform: LocalModelPlatform
        let phase: LocalModelRuntimePhase
        let modelIDs: [String]
        let defaultModelID: String?
        let diagnostic: String
        let engineMemoryBytes: Int64?
        let hasUnloadedCatalogOnly: Bool

        init(
            platform: LocalModelPlatform,
            phase: LocalModelRuntimePhase,
            modelIDs: [String],
            defaultModelID: String?,
            diagnostic: String,
            engineMemoryBytes: Int64?,
            hasUnloadedCatalogOnly: Bool = false
        ) {
            self.platform = platform
            self.phase = phase
            self.modelIDs = modelIDs
            self.defaultModelID = defaultModelID
            self.diagnostic = diagnostic
            self.engineMemoryBytes = engineMemoryBytes
            self.hasUnloadedCatalogOnly = hasUnloadedCatalogOnly
        }
    }

    public struct FastActivityGateResult: Equatable, Sendable {
        public let hasModelProcessCandidate: Bool
        public let openCandidatePorts: Set<Int>

        public var isCompletelyIdle: Bool {
            !hasModelProcessCandidate && openCandidatePorts.isEmpty
        }

        public init(hasModelProcessCandidate: Bool, openCandidatePorts: Set<Int>) {
            self.hasModelProcessCandidate = hasModelProcessCandidate
            self.openCandidatePorts = openCandidatePorts
        }
    }

    public init() {}

    /// Zero-subprocess `< 1 ms` Darwin kernel + POSIX loopback gate.
    /// Avoids spawning `lsof`, `ps`, `launchctl`, or `URLSession` when no local model
    /// process or candidate TCP port is active on this Mac.
    public static func fastActivityGate(configuredPort: Int? = nil) -> FastActivityGateResult {
        var watchPorts = Set(LocalModelPlatformAdapterRegistry.defaultPorts)
        if let configuredPort, (1...65_535).contains(configuredPort) {
            watchPorts.insert(configuredPort)
        }

        let currentUID = UInt32(getuid())
        let pids = LocalPortRadarScanner.allProcessIDs()
        var hasModelProcess = false
        var openPorts = Set<Int>()

        for pid in pids where pid > 0 {
            guard let bsd = LocalPortRadarScanner.bsdInfo(pid: pid) else { continue }
            let execPath = LocalPortRadarScanner.executablePath(pid: pid)
            let procName = LocalPortRadarScanner.processName(pid: pid, executablePath: execPath)

            if !hasModelProcess {
                if classifyPlatform(text: procName) != nil
                    || (execPath.flatMap { classifyPlatform(text: $0) } != nil) {
                    hasModelProcess = true
                }
            }

            if UInt32(bsd.pbi_uid) == currentUID {
                let sockets = LocalPortRadarScanner.listeningSockets(forPID: pid)
                for socket in sockets {
                    if watchPorts.contains(socket.port)
                        || classifyPlatform(text: procName) != nil
                        || (execPath.flatMap { classifyPlatform(text: $0) } != nil) {
                        openPorts.insert(socket.port)
                    }
                }
            }
        }

        for port in watchPorts where !openPorts.contains(port) {
            if canConnectLoopbackTCP(port: port) {
                openPorts.insert(port)
            }
        }

        return FastActivityGateResult(
            hasModelProcessCandidate: hasModelProcess,
            openCandidatePorts: openPorts
        )
    }

    private static func canConnectLoopbackTCP(port: Int) -> Bool {
        guard (1...65_535).contains(port) else { return false }
        let sock = Darwin.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard sock >= 0 else { return false }
        defer { Darwin.close(sock) }

        let flags = Darwin.fcntl(sock, F_GETFL, 0)
        if flags >= 0 {
            _ = Darwin.fcntl(sock, F_SETFL, flags | O_NONBLOCK)
        }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(port).bigEndian
        addr.sin_addr.s_addr = UInt32(0x7F00_0001).bigEndian // 127.0.0.1

        let connectResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                Darwin.connect(sock, saPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if connectResult == 0 { return true }
        guard errno == EINPROGRESS else { return false }

        var pfd = pollfd(fd: sock, events: Int16(POLLOUT), revents: 0)
        let pollRes = Darwin.poll(&pfd, 1, 25)
        guard pollRes > 0, (pfd.revents & Int16(POLLOUT)) != 0 else { return false }

        var socketError: Int32 = 0
        var errorLen = socklen_t(MemoryLayout<Int32>.size)
        guard Darwin.getsockopt(sock, SOL_SOCKET, SO_ERROR, &socketError, &errorLen) == 0 else {
            return false
        }
        return socketError == 0
    }

    public func discover(
        configuredEndpoint: String? = nil,
        configuredModelID: String? = nil,
        allowFastIdleReturn: Bool = false,
        retainedStoppedInstances: [LocalModelRuntimeInstance] = []
    ) async -> LocalModelRuntimeSnapshot {
        let configuredPort = configuredEndpoint.flatMap { rawValue in
            (try? LocalAIEndpoint(rawValue: rawValue))?.port
        }
        let fastGate = Self.fastActivityGate(configuredPort: configuredPort)
        if allowFastIdleReturn && fastGate.isCompletelyIdle {
            let preservedSupervisors = retainedStoppedInstances.filter {
                $0.phase == .stopped && $0.evidence == [.supervisor]
            }
            let diagnostic = preservedSupervisors.isEmpty
                ? "当前没有发现正在运行的本地模型服务。"
                : "当前没有发现正在运行的本地模型服务；已识别未启动的守护配置。"
            return LocalModelRuntimeSnapshot(
                instances: preservedSupervisors,
                diagnostic: diagnostic
            )
        }

        let lsofResult = Self.runSystemCommand(
            executable: "/usr/sbin/lsof",
            arguments: ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fpcn"]
        )
        let establishedResult = Self.runSystemCommand(
            executable: "/usr/sbin/lsof",
            arguments: ["-nP", "-iTCP", "-sTCP:ESTABLISHED", "-Fpcn"]
        )
        let processResult = Self.runSystemCommand(
            executable: "/bin/ps",
            arguments: ["-axo", "pid=,ppid=,uid=,rss=,lstart=,comm=,args="]
        )
        let listenerRecords = Self.parseLsofFieldOutput(lsofResult.output)
        let establishedConnections = Self.parseEstablishedFieldOutput(establishedResult.output)
        let processRecords = Self.parseProcessList(
            processResult.output,
            executablePathResolver: LocalPortRadarScanner.executablePath(pid:)
        )
        let localAddresses = Self.localIPv4Addresses()

        let activeListenerPorts = Set(listenerRecords.map { $0.listener.port })
            .union(fastGate.openCandidatePorts)
        var candidatesByPort: [Int: Candidate] = [:]
        func registerCandidate(
            port: Int,
            processID: Int32?,
            platformHint: LocalModelPlatform?,
            isConfigured: Bool
        ) {
            let existing = candidatesByPort[port]
            candidatesByPort[port] = Candidate(
                port: port,
                processID: existing?.processID ?? processID,
                platformHint: existing?.platformHint ?? platformHint,
                isConfigured: existing?.isConfigured == true || isConfigured
            )
        }
        for record in listenerRecords {
            let process = processRecords[record.pid]
            let platform = process?.platform
                ?? Self.classifyPlatform(text: record.commandName)
            guard platform != nil || LocalModelPlatformAdapterRegistry.defaultPorts.contains(record.listener.port)
                    || record.listener.port == configuredPort else { continue }
            registerCandidate(
                port: record.listener.port,
                processID: record.pid,
                platformHint: platform,
                isConfigured: record.listener.port == configuredPort
            )
        }

        for port in LocalModelPlatformAdapterRegistry.defaultPorts where activeListenerPorts.contains(port) {
            registerCandidate(
                port: port,
                processID: listenerRecords.first(where: { $0.listener.port == port })?.pid,
                platformHint: port == 11434 ? .ollama : (port == 1234 ? .lmStudio : nil),
                isConfigured: port == configuredPort
            )
        }
        if let configuredPort, activeListenerPorts.contains(configuredPort) {
            registerCandidate(
                port: configuredPort,
                processID: listenerRecords.first(where: { $0.listener.port == configuredPort })?.pid,
                platformHint: nil,
                isConfigured: true
            )
        }

        let probePairs = await withTaskGroup(
            of: (Candidate, APIProbe?).self,
            returning: [(Candidate, APIProbe?)].self
        ) { group in
            for candidate in candidatesByPort.values {
                group.addTask {
                    (candidate, await Self.probe(candidate: candidate))
                }
            }
            var values: [(Candidate, APIProbe?)] = []
            for await value in group { values.append(value) }
            return values
        }

        var activeRuntimePlatformsByPID: [Int32: LocalModelPlatform] = [:]
        for (candidate, apiProbe) in probePairs {
            guard let pid = candidate.processID else { continue }
            let process = processRecords[pid]
            guard apiProbe != nil || process?.platform != nil else { continue }
            let platform = apiProbe?.platform
                ?? process?.platform
                ?? candidate.platformHint
                ?? .openAICompatible
            activeRuntimePlatformsByPID[pid] = platform
        }
        for process in processRecords.values {
            if let platform = process.platform,
               activeRuntimePlatformsByPID[process.snapshot.pid] == nil {
                activeRuntimePlatformsByPID[process.snapshot.pid] = platform
            }
        }
        var parentPIDByPID: [Int32: Int32] = [:]
        for (pid, record) in processRecords {
            if let ppid = record.snapshot.parentPID {
                parentPIDByPID[pid] = ppid
            }
        }
        let supervisorInventory = LocalModelSupervisorDiscovery.capture(
            activeRuntimePlatformsByPID: activeRuntimePlatformsByPID,
            parentPIDByPID: parentPIDByPID
        )
        let supervisorsByProcessID = supervisorInventory.byProcessID

        var instances: [LocalModelRuntimeInstance] = []
        var representedProcessIDs = Set<Int32>()
        for (candidate, apiProbe) in probePairs {
            let listenerMatches = listenerRecords.filter {
                $0.listener.port == candidate.port
                    && (candidate.processID == nil || $0.pid == candidate.processID)
            }
            let listeners = listenerMatches.map(\.listener)
            let process = candidate.processID.flatMap { processRecords[$0] }
            let supervisor = process.flatMap { supervisorsByProcessID[$0.snapshot.pid] }
            guard apiProbe != nil || process?.platform != nil || !listeners.isEmpty && candidate.isConfigured else {
                continue
            }
            if let pid = process?.snapshot.pid { representedProcessIDs.insert(pid) }
            let platform = apiProbe?.platform
                ?? process?.platform
                ?? candidate.platformHint
                ?? .openAICompatible
            let exposure = Self.exposure(for: listeners)
            var evidence: [LocalModelEvidenceKind] = []
            if process != nil { evidence.append(.process) }
            if supervisor != nil { evidence.append(.supervisor) }
            if !listeners.isEmpty { evidence.append(.listener) }
            if apiProbe != nil { evidence.append(.platformAPI) }
            if candidate.isConfigured { evidence.append(.userConfiguration) }
            let phase = apiProbe?.phase ?? .runningUnverified
            let diagnostic = apiProbe?.diagnostic
                ?? "发现进程或监听端口，但平台 API 尚未确认模型身份。"
            let clients = Self.clientConnections(
                forPort: candidate.port,
                serverProcessID: process?.snapshot.pid,
                connections: establishedConnections
            )
            let issues = Self.runtimeIssues(
                candidate: candidate,
                platform: platform,
                apiProbe: apiProbe,
                process: process,
                supervisor: supervisor,
                listeners: listeners,
                clients: clients,
                configuredModelID: configuredModelID
            )
            let stableID = "\(platform.rawValue):\(candidate.processID.map(String.init) ?? "api"):\(candidate.port)"
            instances.append(
                LocalModelRuntimeInstance(
                    id: stableID,
                    platform: platform,
                    phase: phase,
                    modelIDs: apiProbe?.modelIDs ?? [],
                    defaultModelID: apiProbe?.defaultModelID,
                    modelPaths: process?.modelPaths ?? [],
                    process: process?.snapshot,
                    supervisor: supervisor,
                    listeners: listeners.isEmpty
                        ? [LocalModelListener(host: "127.0.0.1", port: candidate.port)]
                        : listeners,
                    exposure: listeners.isEmpty ? .unknown : exposure,
                    localNetworkAddresses: exposure == .localNetwork
                        ? localAddresses.map { "\($0):\(candidate.port)" }
                        : [],
                    evidence: evidence,
                    diagnostic: diagnostic,
                    engineMemoryBytes: apiProbe?.engineMemoryBytes,
                    clients: clients,
                    issues: issues
                )
            )
        }

        for process in processRecords.values where process.platform != nil {
            guard !representedProcessIDs.contains(process.snapshot.pid) else { continue }
            let platform = process.platform ?? .openAICompatible
            let supervisor = supervisorsByProcessID[process.snapshot.pid]
            var evidence: [LocalModelEvidenceKind] = [.process]
            if supervisor != nil { evidence.append(.supervisor) }
            instances.append(
                LocalModelRuntimeInstance(
                    id: "\(platform.rawValue):\(process.snapshot.pid):process",
                    platform: platform,
                    phase: .runningUnverified,
                    modelIDs: [],
                    defaultModelID: nil,
                    modelPaths: process.modelPaths,
                    process: process.snapshot,
                    supervisor: supervisor,
                    listeners: [],
                    exposure: .unknown,
                    localNetworkAddresses: [],
                    evidence: evidence,
                    diagnostic: "发现模型相关进程，但没有确认到监听地址或可用模型。"
                )
            )
        }

        let representedSupervisorIDs = Set(instances.compactMap { $0.supervisor?.id })
        let activePlatforms = Set(instances.filter { $0.phase != .stopped }.map(\.platform))
        instances.append(
            contentsOf: Self.stoppedSupervisorInstances(
                from: supervisorInventory.supervisors,
                representedSupervisorIDs: representedSupervisorIDs,
                activePlatforms: activePlatforms
            )
        )

        instances.sort { lhs, rhs in
            let lhsRank = Self.phaseRank(lhs.phase)
            let rhsRank = Self.phaseRank(rhs.phase)
            if lhsRank != rhsRank { return lhsRank < rhsRank }
            if lhs.platform != rhs.platform {
                return lhs.platform.displayName < rhs.platform.displayName
            }
            return (lhs.process?.pid ?? 0) < (rhs.process?.pid ?? 0)
        }

        let commandFailures = [lsofResult, establishedResult, processResult].filter { $0.exitCode != 0 }
        let diagnostic: String
        if let healthy = instances.first(where: { $0.phase == .runningHealthy }) {
            diagnostic = CoreText.format("已确认 %@ 的进程、地址与模型 API。", "\(healthy.platform.displayName)")
        } else if instances.contains(where: { $0.phase == .runningUnverified || $0.phase == .failed }) {
            diagnostic = "发现模型相关运行迹象，但 API 或模型身份尚未完整确认。"
        } else if !instances.isEmpty {
            diagnostic = "当前没有发现正在运行的本地模型服务；已识别未启动的守护配置。"
        } else if !commandFailures.isEmpty || supervisorInventory.commandFailed {
            diagnostic = "没有发现可用模型服务；部分系统进程证据无法读取。"
        } else {
            diagnostic = "当前没有发现正在运行的本地模型服务。"
        }

        return LocalModelRuntimeSnapshot(instances: instances, diagnostic: diagnostic)
    }

    public static func parseLsofFieldOutput(_ output: String) -> [LocalModelListenerRecord] {
        var records: [LocalModelListenerRecord] = []
        var currentPID: Int32?
        var currentCommand = ""
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            guard let field = line.first else { continue }
            let value = String(line.dropFirst())
            switch field {
            case "p":
                currentPID = Int32(value)
                currentCommand = ""
            case "c":
                currentCommand = Self.sanitizedProcessLabel(value)
            case "n":
                guard let pid = currentPID,
                      let listener = parseListener(value) else { continue }
                records.append(
                    LocalModelListenerRecord(
                        pid: pid,
                        commandName: currentCommand,
                        listener: listener
                    )
                )
            default:
                continue
            }
        }
        return records
    }

    public static func parseListener(_ rawValue: String) -> LocalModelListener? {
        var value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if let suffix = value.range(of: " (LISTEN)") { value.removeSubrange(suffix.lowerBound...) }
        let host: String
        let portText: String
        if value.hasPrefix("[") {
            guard let close = value.lastIndex(of: "]"),
                  value.index(after: close) < value.endIndex,
                  value[value.index(after: close)] == ":" else { return nil }
            host = String(value[value.index(after: value.startIndex)..<close])
            portText = String(value[value.index(close, offsetBy: 2)...])
        } else {
            guard let colon = value.lastIndex(of: ":") else { return nil }
            host = String(value[..<colon])
            portText = String(value[value.index(after: colon)...])
        }
        guard let port = Int(portText), (1...65_535).contains(port), !host.isEmpty else { return nil }
        return LocalModelListener(host: host, port: port)
    }

    public static func parseEstablishedFieldOutput(
        _ output: String
    ) -> [LocalModelTCPConnectionRecord] {
        var records: [LocalModelTCPConnectionRecord] = []
        var currentPID: Int32?
        var currentCommand = ""
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            guard let field = line.first else { continue }
            var value = String(line.dropFirst())
            switch field {
            case "p":
                currentPID = Int32(value)
                currentCommand = ""
            case "c":
                currentCommand = sanitizedProcessLabel(value)
            case "n":
                guard let processID = currentPID else { continue }
                if let state = value.range(of: " (ESTABLISHED)") {
                    value.removeSubrange(state.lowerBound...)
                }
                let endpoints = value.components(separatedBy: "->")
                guard endpoints.count == 2,
                      let local = parseListener(endpoints[0]),
                      let remote = parseListener(endpoints[1]) else { continue }
                records.append(
                    LocalModelTCPConnectionRecord(
                        processID: processID,
                        commandName: currentCommand,
                        localEndpoint: local,
                        remoteEndpoint: remote
                    )
                )
            default:
                continue
            }
        }
        return records
    }

    public static func clientConnections(
        forPort port: Int,
        serverProcessID: Int32?,
        connections: [LocalModelTCPConnectionRecord]
    ) -> [LocalModelClientConnection] {
        connections.compactMap { connection in
            guard connection.processID != serverProcessID else { return nil }
            let endpoint: LocalModelListener
            if connection.remoteEndpoint.port == port {
                endpoint = connection.localEndpoint
            } else if connection.localEndpoint.port == port {
                endpoint = connection.remoteEndpoint
            } else {
                return nil
            }
            return LocalModelClientConnection(
                processID: connection.processID,
                commandName: connection.commandName.isEmpty ? "未知客户端" : connection.commandName,
                endpoint: endpoint
            )
        }
    }

    private static func runtimeIssues(
        candidate: Candidate,
        platform: LocalModelPlatform,
        apiProbe: APIProbe?,
        process: ProcessRecord?,
        supervisor: LocalModelSupervisorSnapshot?,
        listeners: [LocalModelListener],
        clients: [LocalModelClientConnection],
        configuredModelID: String?
    ) -> [LocalModelRuntimeIssue] {
        var issues: [LocalModelRuntimeIssue] = []
        if candidate.isConfigured,
           apiProbe == nil,
           process?.platform == nil,
           !listeners.isEmpty {
            issues.append(.init(
                kind: .configuredPortConflict,
                title: "配置端口被其他进程占用",
                detail: CoreText.format("127.0.0.1:%@ 由 %@ 监听，但没有返回可验证的模型 API。", "\(candidate.port)", (process?.snapshot.commandName ?? "未知进程")),
                isWarning: true
            ))
        }
        let preferred = configuredModelID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if candidate.isConfigured,
           !preferred.isEmpty,
           let apiProbe,
           !apiProbe.modelIDs.contains(where: {
               $0.caseInsensitiveCompare(preferred) == .orderedSame
           }) {
            issues.append(.init(
                kind: .modelSelectionMismatch,
                title: "已选模型短 ID 不在服务列表",
                detail: CoreText.format("当前配置为“%@”，请从该服务实际返回的短 ID 中重新选择；不要填写模型文件路径。", "\(preferred)"),
                isWarning: true
            ))
        }
        if let supervisor,
           !supervisor.isDisabled,
           supervisor.keepAlive || supervisor.runAtLoad {
            issues.append(.init(
                kind: .automaticRestart,
                title: "关闭 PID 后可能自动重启",
                detail: "\(supervisor.label) · \(supervisor.restartDescription)。",
                isWarning: true
            ))
        } else if supervisor == nil,
                  let snapshot = process?.snapshot,
                  let ppid = snapshot.parentPID,
                  ppid > 1 {
            let parentLabel = snapshot.parentExecutablePath
                .map { URL(fileURLWithPath: $0).lastPathComponent }
                ?? snapshot.parentCommandName
            if let parentLabel, !parentLabel.isEmpty,
               !Self.isInteractiveShellOrSystemParent(parentLabel) {
                issues.append(.init(
                    kind: .automaticRestart,
                    title: "父守护进程仍在运行",
                    detail: CoreText.format("父进程 PID %@（%@）正在管理该进程；仅关闭子进程可能被重新拉起。", "\(ppid)", "\(parentLabel)"),
                    isWarning: true
                ))
            }
        }
        if !clients.isEmpty {
            issues.append(.init(
                kind: .activeClients,
                title: "有客户端正在连接",
                detail: CoreText.format("当前观察到 %@ 个客户端连接；关闭服务会中断它们正在进行的请求。", "\(clients.count)"),
                isWarning: true
            ))
        }
        if listeners.contains(where: { $0.isWildcard || !$0.isLoopback }) {
            issues.append(.init(
                kind: .localNetworkExposure,
                title: "服务可能被局域网访问",
                detail: "监听地址不只限于 127.0.0.1；CleanNest 只提示风险，不修改防火墙或绑定地址。",
                isWarning: true
            ))
        }
        if let apiProbe, apiProbe.hasUnloadedCatalogOnly {
            issues.append(.init(
                kind: .noLoadedModel,
                title: "服务在运行，但没有模型驻留",
                detail: "模型 API 响应正常，但所有模型当前均为未加载状态（unloaded）。",
                isWarning: false
            ))
        } else if let apiProbe, platform == .ollama, apiProbe.modelIDs.isEmpty {
            issues.append(.init(
                kind: .noLoadedModel,
                title: "服务在运行，但没有模型驻留",
                detail: "Ollama /api/ps 当前没有列出已加载模型；这不是健康推理实例。",
                isWarning: false
            ))
        } else if apiProbe?.phase != .runningHealthy {
            issues.append(.init(
                kind: .apiUnverified,
                title: "模型 API 尚未完整确认",
                detail: "进程或端口存在不等于模型可调用；需要平台 API 返回有效短 ID。",
                isWarning: false
            ))
        }
        return issues
    }

    public static func classifyPlatform(text rawText: String) -> LocalModelPlatform? {
        LocalModelPlatformAdapterRegistry.classify(processText: rawText)
    }

    private static let psDateFormatterLock = NSLock()
    private static let psDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE MMM d HH:mm:ss yyyy"
        return formatter
    }()

    private static func isInteractiveShellOrSystemParent(_ name: String) -> Bool {
        let lower = URL(fileURLWithPath: name).lastPathComponent.lowercased()
        return [
            "launchd", "zsh", "bash", "sh", "fish", "tmux", "screen",
            "login", "sshd", "sudo"
        ].contains(lower)
    }

    static func stoppedSupervisorInstances(
        from supervisors: [LocalModelSupervisorSnapshot],
        representedSupervisorIDs: Set<String>,
        activePlatforms: Set<LocalModelPlatform>
    ) -> [LocalModelRuntimeInstance] {
        supervisors.compactMap { supervisor in
            guard !representedSupervisorIDs.contains(supervisor.id),
                  supervisor.processID == nil,
                  !activePlatforms.contains(supervisor.platform) || supervisor.isDisabled else {
                return nil
            }
            return LocalModelRuntimeInstance(
                id: "supervisor:\(supervisor.id)",
                platform: supervisor.platform,
                phase: .stopped,
                modelIDs: [],
                defaultModelID: nil,
                process: nil,
                supervisor: supervisor,
                listeners: [],
                exposure: .unknown,
                localNetworkAddresses: [],
                evidence: [.supervisor],
                diagnostic: supervisor.isDisabled
                    ? CoreText.format("已发现停用的 %@，当前不会自动拉起模型服务。", "\(supervisor.kind.displayName)")
                    : "已发现模型守护配置，但当前没有对应进程。"
            )
        }
    }

    static func parseProcessList(
        _ output: String,
        executablePathResolver: ((Int32) -> String?)? = nil
    ) -> [Int32: ProcessRecord] {
        psDateFormatterLock.lock()
        defer { psDateFormatterLock.unlock() }
        var rawRecords: [Int32: ProcessRecord] = [:]
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let components = rawLine.split(omittingEmptySubsequences: true, whereSeparator: \.isWhitespace)
            guard components.count >= 9,
                  let pid = Int32(components[0]) else { continue }

            let hasPPIDColumn = components.count >= 10 && Int64(components[3]) != nil
            let parentPID: Int32?
            let ownerUserID: UInt32
            let rssKiB: Int64
            let dateStartIndex: Int
            if hasPPIDColumn {
                guard let parsedPPID = Int32(components[1]),
                      let parsedUID = UInt32(components[2]),
                      let parsedRSS = Int64(components[3]) else { continue }
                parentPID = parsedPPID
                ownerUserID = parsedUID
                rssKiB = parsedRSS
                dateStartIndex = 4
            } else {
                guard let parsedUID = UInt32(components[1]),
                      let parsedRSS = Int64(components[2]) else { continue }
                parentPID = nil
                ownerUserID = parsedUID
                rssKiB = parsedRSS
                dateStartIndex = 3
            }

            let commandIndex = dateStartIndex + 5
            guard components.count > commandIndex else { continue }
            let dateText = components[dateStartIndex..<commandIndex].joined(separator: " ")
            let command = sanitizedProcessLabel(String(components[commandIndex]))
            let arguments = components.count > commandIndex + 1
                ? components[(commandIndex + 1)...].joined(separator: " ")
                : ""
            let kernelExecutable = executablePathResolver?(pid)
                .flatMap { $0.isEmpty ? nil : $0 }
            let executable = kernelExecutable
                ?? Self.executablePathFromProcessArguments(
                    command: command,
                    arguments: arguments
                )
            let primaryCommand = executable ?? command
            let classificationText = arguments.isEmpty ? primaryCommand : arguments
            let platform = classifyPlatform(text: classificationText)
                ?? executable.flatMap { classifyPlatform(text: $0) }
                ?? classifyPlatform(text: primaryCommand)
            let footprint = ProcessMemoryInspector.memoryFootprint(pid: pid)
            let extractedModelPaths = platform != nil
                ? ActiveLocalModelMatcher.extractModelPaths(fromProcessArguments: arguments)
                : []
            rawRecords[pid] = ProcessRecord(
                snapshot: LocalModelProcessSnapshot(
                    pid: pid,
                    commandName: command,
                    executablePath: executable,
                    residentMemoryBytes: max(0, rssKiB) * 1_024,
                    startedAt: psDateFormatter.date(from: dateText),
                    ownerUserID: ownerUserID,
                    physicalFootprintBytes: footprint?.physicalFootprintBytes,
                    parentPID: parentPID
                ),
                platform: platform,
                modelPaths: extractedModelPaths
            )
        }

        // Second pass: resolve parent command/executable metadata only for model
        // runtime processes so we never incur extra kernel calls per process.
        var enriched: [Int32: ProcessRecord] = [:]
        enriched.reserveCapacity(rawRecords.count)
        for (pid, record) in rawRecords {
            guard record.platform != nil,
                  let ppid = record.snapshot.parentPID,
                  ppid > 1 else {
                enriched[pid] = record
                continue
            }
            let parentRecord = rawRecords[ppid]
            let parentExecutable = parentRecord?.snapshot.executablePath
                ?? executablePathResolver?(ppid)
            let parentCommand = parentRecord?.snapshot.commandName
                ?? parentExecutable.map { URL(fileURLWithPath: $0).lastPathComponent }
            enriched[pid] = ProcessRecord(
                snapshot: LocalModelProcessSnapshot(
                    pid: record.snapshot.pid,
                    commandName: record.snapshot.commandName,
                    executablePath: record.snapshot.executablePath,
                    residentMemoryBytes: record.snapshot.residentMemoryBytes,
                    startedAt: record.snapshot.startedAt,
                    ownerUserID: record.snapshot.ownerUserID,
                    physicalFootprintBytes: record.snapshot.physicalFootprintBytes,
                    parentPID: ppid,
                    parentCommandName: parentCommand,
                    parentExecutablePath: parentExecutable
                ),
                platform: record.platform,
                modelPaths: record.modelPaths
            )
        }
        return enriched
    }

    private static func executablePathFromProcessArguments(
        command: String,
        arguments: String
    ) -> String? {
        if let first = arguments.split(whereSeparator: \.isWhitespace).first {
            let value = String(first).trimmingCharacters(in: CharacterSet(charactersIn: "\\\"'"))
            if value.hasPrefix("/") { return value }
        }
        return command.hasPrefix("/") ? command : nil
    }

    private static func probe(candidate: Candidate) async -> APIProbe? {
        let adapter = LocalModelPlatformAdapterRegistry.adapter(for: candidate.platformHint)
        if adapter?.apiStyle == .ollama || candidate.port == 11_434 {
            return await probeOllama(port: candidate.port)
        }
        return await probeOpenAICompatible(port: candidate.port, hint: candidate.platformHint)
    }

    private static func probeOpenAICompatible(
        port: Int,
        hint: LocalModelPlatform?
    ) async -> APIProbe? {
        guard let modelsURL = URL(string: "http://127.0.0.1:\(port)/v1/models") else { return nil }
        let modelsResponse = await request(modelsURL, timeout: 1.8, maximumBytes: 512 * 1_024)
        guard let modelsResponse else { return nil }
        guard (200...299).contains(modelsResponse.statusCode) else {
            let diagnostic = modelsResponse.statusCode == 401 || modelsResponse.statusCode == 403
                ? "服务正在监听，但模型 API 需要认证；CleanNest 不读取或保存密钥。"
                : CoreText.format("服务正在监听，但 /v1/models 返回 HTTP %@。", "\(modelsResponse.statusCode)")
            return APIProbe(
                platform: hint ?? .openAICompatible,
                phase: .runningUnverified,
                modelIDs: [],
                defaultModelID: nil,
                diagnostic: diagnostic,
                engineMemoryBytes: nil
            )
        }

        guard let parsedModels = OpenAIModelsResponseParser.parse(modelsResponse.data) else {
            return APIProbe(
                platform: hint ?? .openAICompatible,
                phase: .runningUnverified,
                modelIDs: [],
                defaultModelID: nil,
                diagnostic: "服务响应了 /v1/models，但返回结构无法确认。",
                engineMemoryBytes: nil
            )
        }
        let ownerNames = parsedModels.compactMap(\.ownedBy).map { $0.lowercased() }
        let platform: LocalModelPlatform
        if ownerNames.contains(where: { $0.contains("omlx") }) {
            platform = .omlx
        } else if ownerNames.contains(where: { $0.contains("mlx-serve") || $0.contains("mlx_serve") }) {
            platform = .mlxServe
        } else {
            platform = hint ?? .openAICompatible
        }

        let residentModels = parsedModels.filter(\.isResidentInMemory)
        let residentBytesSum = UnifiedMemorySandboxCalculator.saturatingSum(
            residentModels.compactMap(\.bytesResident).filter { $0 > 0 }
        )

        var defaultModelID: String?
        var engineMemoryBytes: Int64?
        if let healthURL = URL(string: "http://127.0.0.1:\(port)/health"),
           let health = await request(healthURL, timeout: 1.2, maximumBytes: 32 * 1_024),
           (200...299).contains(health.statusCode),
           let decoded = try? JSONDecoder().decode(OpenAIHealthEnvelope.self, from: health.data) {
            defaultModelID = decoded.defaultModel
            engineMemoryBytes = decoded.enginePool?.currentModelMemory
        }
        if engineMemoryBytes == nil, residentBytesSum > 0 {
            engineMemoryBytes = residentBytesSum
        }

        if residentModels.isEmpty, !parsedModels.isEmpty {
            return APIProbe(
                platform: platform,
                phase: .runningUnverified,
                modelIDs: [],
                defaultModelID: nil,
                diagnostic: CoreText.format("服务正在运行，但当前没有已驻留内存的模型（共列出 %@ 个未加载模型）。", "\(parsedModels.count)"),
                engineMemoryBytes: nil,
                hasUnloadedCatalogOnly: true
            )
        }

        let loadedIDs = residentModels.map(\.id)
        let resolvedDefault = defaultModelID.flatMap { def in
            loadedIDs.first { $0.caseInsensitiveCompare(def) == .orderedSame } ?? def
        } ?? loadedIDs.first
        let diagnostic: String
        if loadedIDs.isEmpty {
            diagnostic = "模型 API 可读，但当前没有列出可用模型。"
        } else if parsedModels.count > residentModels.count {
            diagnostic = CoreText.format("模型 API 已确认：当前驻留 %@ 个模型（目录共 %@ 个）。", "\(residentModels.count)", "\(parsedModels.count)")
        } else {
            diagnostic = CoreText.format("模型 API 已确认，共列出 %@ 个短 ID。", "\(loadedIDs.count)")
        }
        return APIProbe(
            platform: platform,
            phase: loadedIDs.isEmpty ? .runningUnverified : .runningHealthy,
            modelIDs: loadedIDs,
            defaultModelID: resolvedDefault,
            diagnostic: diagnostic,
            engineMemoryBytes: engineMemoryBytes
        )
    }

    private static func probeOllama(port: Int) async -> APIProbe? {
        guard let tagsURL = URL(string: "http://127.0.0.1:\(port)/api/tags"),
              let tags = await request(tagsURL, timeout: 1.5, maximumBytes: 512 * 1_024),
              (200...299).contains(tags.statusCode),
              (try? JSONDecoder().decode(OllamaTagsEnvelope.self, from: tags.data)) != nil else {
            return nil
        }
        var runningModels: [String] = []
        if let processURL = URL(string: "http://127.0.0.1:\(port)/api/ps"),
           let processResponse = await request(processURL, timeout: 1.5, maximumBytes: 512 * 1_024),
           (200...299).contains(processResponse.statusCode),
           let processEnvelope = try? JSONDecoder().decode(OllamaProcessEnvelope.self, from: processResponse.data) {
            runningModels = processEnvelope.models.map { $0.name ?? $0.model ?? "" }
        }
        return APIProbe(
            platform: .ollama,
            phase: runningModels.isEmpty ? .runningUnverified : .runningHealthy,
            modelIDs: runningModels,
            defaultModelID: runningModels.first,
            diagnostic: runningModels.isEmpty
                ? "Ollama 服务正在运行，但 /api/ps 没有正在加载的模型。"
                : CoreText.format("Ollama 已确认 %@ 个正在运行的模型。", "\(runningModels.count)"),
            engineMemoryBytes: nil
        )
    }

    private static func request(
        _ url: URL,
        timeout: TimeInterval,
        maximumBytes: Int
    ) async -> HTTPResult? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.connectionProxyDictionary = [:]
        configuration.waitsForConnectivity = false
        let redirectDelegate = LocalModelRuntimeNoRedirectDelegate()
        let session = URLSession(
            configuration: configuration,
            delegate: redirectDelegate,
            delegateQueue: nil
        )
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse,
                  data.count <= maximumBytes else { return nil }
            return HTTPResult(statusCode: response.statusCode, data: data)
        } catch {
            return nil
        }
    }

    private static func exposure(for listeners: [LocalModelListener]) -> LocalModelExposure {
        guard !listeners.isEmpty else { return .unknown }
        if listeners.contains(where: { $0.isWildcard || !$0.isLoopback }) {
            return .localNetwork
        }
        return listeners.allSatisfy(\.isLoopback) ? .localOnly : .unknown
    }

    private static func phaseRank(_ phase: LocalModelRuntimePhase) -> Int {
        switch phase {
        case .runningHealthy: return 0
        case .runningUnverified: return 1
        case .failed: return 2
        case .discovering: return 3
        case .unknown: return 4
        case .stopped: return 5
        }
    }

    private static func sanitizedProcessLabel(_ rawValue: String) -> String {
        let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return CleanNestText.stripControlCharacters(value.prefix(128))
    }

    private static func localIPv4Addresses() -> [String] {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return [] }
        defer { freeifaddrs(pointer) }
        var addresses = Set<String>()
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let current = cursor {
            let item = current.pointee
            defer { cursor = item.ifa_next }
            guard let address = item.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET),
                  (item.ifa_flags & UInt32(IFF_UP)) != 0,
                  (item.ifa_flags & UInt32(IFF_LOOPBACK)) == 0 else { continue }
            let name = String(cString: item.ifa_name)
            guard name.hasPrefix("en") else { continue }
            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let length = socklen_t(address.pointee.sa_len)
            guard getnameinfo(
                address,
                length,
                &hostname,
                socklen_t(hostname.count),
                nil,
                0,
                NI_NUMERICHOST
            ) == 0 else { continue }
            addresses.insert(String(cString: hostname))
        }
        return addresses.sorted()
    }

    private static func runSystemCommand(executable: String, arguments: [String]) -> SystemCommandResult {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard data.count <= 4 * 1_024 * 1_024 else {
                return SystemCommandResult(exitCode: -1, output: "")
            }
            return SystemCommandResult(
                exitCode: process.terminationStatus,
                output: String(decoding: data, as: UTF8.self)
            )
        } catch {
            return SystemCommandResult(exitCode: -1, output: "")
        }
    }
}

enum LocalModelRuntimeNetworkPolicy {
    static func redirectedRequest(_ proposedRequest: URLRequest) -> URLRequest? {
        // Discovery is deliberately restricted to the original loopback URL.
        // A local service must not be able to redirect this read-only probe to
        // a LAN or public endpoint.
        nil
    }
}

private final class LocalModelRuntimeNoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(LocalModelRuntimeNetworkPolicy.redirectedRequest(request))
    }
}

private struct SystemCommandResult {
    let exitCode: Int32
    let output: String
}

private struct HTTPResult {
    let statusCode: Int
    let data: Data
}

public struct ParsedOpenAIModelEntry: Equatable, Sendable {
    public let id: String
    public let ownedBy: String?
    public let loaded: Bool?
    public let state: String?
    public let bytesResident: Int64?

    public init(
        id: String,
        ownedBy: String? = nil,
        loaded: Bool? = nil,
        state: String? = nil,
        bytesResident: Int64? = nil
    ) {
        self.id = id
        self.ownedBy = ownedBy
        self.loaded = loaded
        self.state = state
        self.bytesResident = bytesResident
    }

    public var isResidentInMemory: Bool {
        if loaded == false {
            return false
        }
        if let normalizedState = state?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           Self.nonResidentStates.contains(normalizedState) {
            return false
        }
        return true
    }

    private static let nonResidentStates: Set<String> = [
        "unloaded",
        "not-loaded",
        "not_loaded",
        "idle_unloaded",
        "stopped",
        "evicted",
        "offline"
    ]
}

public enum OpenAIModelsResponseParser {
    public static let maximumPayloadBytes = 512 * 1_024

    private struct RawModel: Decodable {
        let id: String
        let ownedBy: String?
        let loaded: Bool?
        let state: String?
        let bytesResident: Int64?

        enum CodingKeys: String, CodingKey {
            case id
            case ownedBy = "owned_by"
            case loaded
            case state
            case bytesResident = "bytes_resident"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try container.decode(String.self, forKey: .id)
            self.ownedBy = try container.decodeIfPresent(String.self, forKey: .ownedBy)
            self.loaded = try container.decodeIfPresent(Bool.self, forKey: .loaded)
            self.state = try container.decodeIfPresent(String.self, forKey: .state)
            if let value = try? container.decodeIfPresent(Int64.self, forKey: .bytesResident) {
                self.bytesResident = max(0, value)
            } else if let value = try? container.decodeIfPresent(UInt64.self, forKey: .bytesResident) {
                self.bytesResident = value > UInt64(Int64.max) ? Int64.max : Int64(value)
            } else if let value = try? container.decodeIfPresent(Double.self, forKey: .bytesResident),
                      value.isFinite,
                      value >= 0 {
                self.bytesResident = value >= Double(Int64.max) ? Int64.max : Int64(value)
            } else {
                self.bytesResident = nil
            }
        }
    }

    private struct FlexibleEnvelope: Decodable {
        let data: [RawModel]?
        let models: [RawModel]?

        var resolvedEntries: [ParsedOpenAIModelEntry]? {
            guard let rawModels = data ?? models else { return nil }
            return rawModels.compactMap { raw in
                let trimmed = raw.id.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                return ParsedOpenAIModelEntry(
                    id: trimmed,
                    ownedBy: raw.ownedBy,
                    loaded: raw.loaded,
                    state: raw.state,
                    bytesResident: raw.bytesResident
                )
            }
        }
    }

    public static func parse(_ data: Data) -> [ParsedOpenAIModelEntry]? {
        guard !data.isEmpty, data.count <= maximumPayloadBytes else { return nil }
        let decoder = JSONDecoder()
        if let envelope = try? decoder.decode(FlexibleEnvelope.self, from: data),
           let entries = envelope.resolvedEntries {
            return entries
        }

        guard let firstNonWhitespace = data.first(where: { byte in
            byte != 0x20 && byte != 0x0A && byte != 0x0D && byte != 0x09
        }),
              firstNonWhitespace == UInt8(ascii: "{") || firstNonWhitespace == UInt8(ascii: "[") else {
            return nil
        }

        let sanitized = sanitizeMalformedJSONContainerClosers(data)
        guard sanitized != data,
              let envelope = try? decoder.decode(FlexibleEnvelope.self, from: sanitized),
              let entries = envelope.resolvedEntries else {
            return nil
        }
        return entries
    }

    static func sanitizeMalformedJSONContainerClosers(_ data: Data) -> Data {
        var out: [UInt8] = []
        out.reserveCapacity(data.count)
        var stack: [UInt8] = []
        var inString = false
        var escaped = false

        for byte in data {
            if inString {
                out.append(byte)
                if escaped {
                    escaped = false
                } else if byte == UInt8(ascii: "\\") {
                    escaped = true
                } else if byte == UInt8(ascii: "\"") {
                    inString = false
                }
                continue
            }

            switch byte {
            case UInt8(ascii: "\""):
                inString = true
                out.append(byte)
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                stack.append(byte)
                out.append(byte)
            case UInt8(ascii: "}"):
                if stack.last == UInt8(ascii: "{") {
                    stack.removeLast()
                    out.append(byte)
                }
            case UInt8(ascii: "]"):
                if stack.last == UInt8(ascii: "[") {
                    stack.removeLast()
                    out.append(byte)
                }
            default:
                out.append(byte)
            }
        }
        return Data(out)
    }
}

private struct OpenAIHealthEnvelope: Decodable {
    struct EnginePool: Decodable {
        let currentModelMemory: Int64?

        enum CodingKeys: String, CodingKey {
            case currentModelMemory = "current_model_memory"
        }
    }

    let defaultModel: String?
    let enginePool: EnginePool?

    enum CodingKeys: String, CodingKey {
        case defaultModel = "default_model"
        case enginePool = "engine_pool"
    }
}

private struct OllamaTagsEnvelope: Decodable {
    let models: [OllamaModel]
}

private struct OllamaProcessEnvelope: Decodable {
    let models: [OllamaModel]
}

private struct OllamaModel: Decodable {
    let name: String?
    let model: String?
}

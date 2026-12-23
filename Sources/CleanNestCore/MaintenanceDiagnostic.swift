import Darwin
import Foundation

public enum MaintenanceEvidenceState: String, Codable, Equatable, Sendable {
    case noAnomalyDetected
    case anomalyDetected
    case uncertain

    public var title: String {
        switch self {
        case .noAnomalyDetected: return "基础检查未发现异常"
        case .anomalyDetected: return "发现可验证异常"
        case .uncertain: return "自动检查无法确认"
        }
    }
}

public enum MaintenanceEvidenceReasonCode: String, Codable, Equatable, Sendable {
    case quickLookResponsive = "quicklook_responsive"
    case quickLookIdleNoActiveHelpers = "quicklook_idle_no_helpers"
    case quickLookProcessHighResource = "quicklook_high_resource"
    case quickLookProbeFailed = "quicklook_probe_failed"
    case quickLookProbeUncertain = "quicklook_probe_uncertain"
    case processRunningNormal = "process_running_normal"
    case processHighResourceAnomaly = "process_high_resource_anomaly"
    case processMissing = "process_missing"
    case processPartialMissing = "process_partial_missing"
    case processProbeUncertain = "process_probe_uncertain"
    case legacyMigrated = "legacy_migrated"
}

public enum MaintenanceRunReasonCode: String, Codable, Equatable, Sendable {
    case commandFailed = "command_failed"
    case quickLookBasicVerified = "quicklook_basic_verified"
    case quickLookCacheResetSnapshotClean = "quicklook_cache_reset_snapshot_clean"
    case quickLookNotRecovered = "quicklook_not_recovered"
    case quickLookInconclusive = "quicklook_inconclusive"
    case processReplacedWithNewPID = "process_replaced_new_pid"
    case processRelaunchedFromMissing = "process_relaunched_from_missing"
    case processPartiallyRecovered = "process_partially_recovered"
    case processNotRecovered = "process_not_recovered"
    case processUnchangedInconclusive = "process_unchanged_inconclusive"
    case legacyMigrated = "legacy_migrated"
}

/// Tracks active maintenance operation ownership via UUID tokens so cancelling an
/// in-flight operation and immediately starting a new one never lets the cancelled
/// task's unwind or `defer` clobber the newer operation's state or task handle.
public struct MaintenanceOperationTokenLock: Equatable, Sendable {
    public private(set) var activeToken: UUID?

    public init(activeToken: UUID? = nil) {
        self.activeToken = activeToken
    }

    @discardableResult
    public mutating func begin(token: UUID = UUID()) -> UUID {
        activeToken = token
        return token
    }

    public func isCurrent(_ token: UUID) -> Bool {
        activeToken == token
    }

    @discardableResult
    public mutating func cancelActive() -> Bool {
        guard activeToken != nil else { return false }
        activeToken = nil
        return true
    }

    @discardableResult
    public mutating func finish(token: UUID) -> Bool {
        guard activeToken == token else { return false }
        activeToken = nil
        return true
    }
}

public struct MaintenanceProcessTelemetry: Codable, Equatable, Sendable {
    public let processName: String
    public let pid: Int32
    public let physicalFootprintBytes: Int64
    public let cpuPercent: Double?
    public let ownerUserID: UInt32

    public init(
        processName: String,
        pid: Int32,
        physicalFootprintBytes: Int64,
        cpuPercent: Double? = nil,
        ownerUserID: UInt32 = 0
    ) {
        self.processName = processName
        self.pid = pid
        self.physicalFootprintBytes = max(0, physicalFootprintBytes)
        self.cpuPercent = cpuPercent
        self.ownerUserID = ownerUserID
    }
}

public struct MaintenanceEvidence: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let action: MaintenanceAction
    public let checkedAt: Date
    public let state: MaintenanceEvidenceState
    public let reasonCode: MaintenanceEvidenceReasonCode
    public let headline: String
    public let detail: String
    public let processIDs: [Int32]
    public let processTelemetry: [MaintenanceProcessTelemetry]
    public let supplementaryNote: String?

    private enum CodingKeys: String, CodingKey {
        case id
        case action
        case checkedAt
        case state
        case reasonCode
        case headline
        case detail
        case processIDs
        case processTelemetry
        case supplementaryNote
    }

    public init(
        id: UUID = UUID(),
        action: MaintenanceAction,
        checkedAt: Date = Date(),
        state: MaintenanceEvidenceState,
        reasonCode: MaintenanceEvidenceReasonCode = .legacyMigrated,
        headline: String,
        detail: String,
        processIDs: [Int32] = [],
        processTelemetry: [MaintenanceProcessTelemetry] = [],
        supplementaryNote: String? = nil
    ) {
        self.id = id
        self.action = action
        self.checkedAt = checkedAt
        self.state = state
        self.reasonCode = reasonCode
        self.headline = headline
        self.detail = detail
        self.processIDs = processIDs.sorted()
        self.processTelemetry = processTelemetry.sorted {
            if $0.processName != $1.processName { return $0.processName < $1.processName }
            return $0.pid < $1.pid
        }
        self.supplementaryNote = supplementaryNote
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(UUID.self, forKey: .id)
        let action = try container.decode(MaintenanceAction.self, forKey: .action)
        let checkedAt = try container.decode(Date.self, forKey: .checkedAt)
        let state = try container.decode(MaintenanceEvidenceState.self, forKey: .state)
        let reasonCode = try container.decodeIfPresent(MaintenanceEvidenceReasonCode.self, forKey: .reasonCode)
            ?? .legacyMigrated
        let headline = try container.decode(String.self, forKey: .headline)
        let detail = try container.decode(String.self, forKey: .detail)
        let processIDs = try container.decodeIfPresent([Int32].self, forKey: .processIDs) ?? []
        let processTelemetry = try container.decodeIfPresent([MaintenanceProcessTelemetry].self, forKey: .processTelemetry) ?? []
        let supplementaryNote = try container.decodeIfPresent(String.self, forKey: .supplementaryNote)
        self.init(
            id: id,
            action: action,
            checkedAt: checkedAt,
            state: state,
            reasonCode: reasonCode,
            headline: headline,
            detail: detail,
            processIDs: processIDs,
            processTelemetry: processTelemetry,
            supplementaryNote: supplementaryNote
        )
    }

    public func pidSummary(emptyLabel: String = "无进程") -> String {
        if !processTelemetry.isEmpty {
            let grouped = Dictionary(grouping: processTelemetry, by: \.processName)
            let parts = grouped.keys.sorted().map { name -> String in
                let pids = (grouped[name] ?? []).map { String($0.pid) }.joined(separator: ",")
                return "\(name) (\(pids))"
            }
            return parts.joined(separator: " · ")
        }
        guard !processIDs.isEmpty else { return emptyLabel }
        return "PID \(processIDs.map(String.init).joined(separator: ", "))"
    }
}

public enum MaintenanceRunOutcome: String, Codable, Equatable, Sendable {
    case verifiedRecovered
    case basicVerificationPassed
    case notRecovered
    case commandFailed
    case inconclusive

    public var title: String {
        switch self {
        case .verifiedRecovered: return "服务已验证恢复"
        case .basicVerificationPassed: return "基础复核通过"
        case .notRecovered: return "执行后仍未恢复"
        case .commandFailed: return "任务没有执行成功"
        case .inconclusive: return "执行完成，但无法确认恢复"
        }
    }

    public var isSuccessful: Bool {
        self == .verifiedRecovered || self == .basicVerificationPassed
    }
}

public struct MaintenanceRunRecord: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let action: MaintenanceAction
    public let startedAt: Date
    public let finishedAt: Date
    public let before: MaintenanceEvidence
    public let after: MaintenanceEvidence
    public let commandSucceeded: Bool
    public let outcome: MaintenanceRunOutcome
    public let reasonCode: MaintenanceRunReasonCode
    public let summary: String
    public let commandSummary: String?

    private enum CodingKeys: String, CodingKey {
        case id
        case action
        case startedAt
        case finishedAt
        case before
        case after
        case commandSucceeded
        case outcome
        case reasonCode
        case summary
        case commandSummary
    }

    public init(
        id: UUID = UUID(),
        action: MaintenanceAction,
        startedAt: Date,
        finishedAt: Date = Date(),
        before: MaintenanceEvidence,
        after: MaintenanceEvidence,
        commandSucceeded: Bool,
        outcome: MaintenanceRunOutcome,
        reasonCode: MaintenanceRunReasonCode = .legacyMigrated,
        summary: String,
        commandSummary: String? = nil
    ) {
        self.id = id
        self.action = action
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.before = before
        self.after = after
        self.commandSucceeded = commandSucceeded
        self.outcome = outcome
        self.reasonCode = reasonCode
        self.summary = summary
        self.commandSummary = commandSummary
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            action: try container.decode(MaintenanceAction.self, forKey: .action),
            startedAt: try container.decode(Date.self, forKey: .startedAt),
            finishedAt: try container.decode(Date.self, forKey: .finishedAt),
            before: try container.decode(MaintenanceEvidence.self, forKey: .before),
            after: try container.decode(MaintenanceEvidence.self, forKey: .after),
            commandSucceeded: try container.decode(Bool.self, forKey: .commandSucceeded),
            outcome: try container.decode(MaintenanceRunOutcome.self, forKey: .outcome),
            reasonCode: try container.decodeIfPresent(MaintenanceRunReasonCode.self, forKey: .reasonCode)
                ?? .legacyMigrated,
            summary: try container.decode(String.self, forKey: .summary),
            commandSummary: try container.decodeIfPresent(String.self, forKey: .commandSummary)
        )
    }
}

public struct MaintenanceCommandStep: Equatable, Sendable {
    public let executable: URL
    public let arguments: [String]
    public let targetLabel: String

    public init(executable: URL, arguments: [String], targetLabel: String) {
        self.executable = executable
        self.arguments = arguments
        self.targetLabel = targetLabel
    }

    public var renderedCommand: String {
        ([executable.path] + arguments).joined(separator: " ")
    }
}

public enum MaintenanceExecutionPlanner {
    /// Plans explicit, unprivileged user-domain commands for a maintenance action.
    /// Never emits `killall` when the target process has no running PIDs:
    /// - Missing Finder -> `/usr/bin/open -a Finder`
    /// - Missing Dock -> `/bin/launchctl kickstart gui/<uid>/com.apple.Dock.agent`
    /// - Missing SystemUIServer -> `/bin/launchctl kickstart gui/<uid>/com.apple.SystemUIServer.agent`
    /// - Missing ControlCenter (macOS 11+) -> `/bin/launchctl kickstart gui/<uid>/com.apple.controlcenter`
    public static func plan(
        action: MaintenanceAction,
        before: MaintenanceEvidence,
        uid: UInt32 = UInt32(Darwin.getuid()),
        osMajorVersion: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    ) -> [MaintenanceCommandStep] {
        switch action {
        case .quickLook:
            return [
                MaintenanceCommandStep(
                    executable: URL(fileURLWithPath: "/usr/bin/qlmanage"),
                    arguments: ["-r", "cache"],
                    targetLabel: "QuickLook"
                )
            ]

        case .finder:
            if runningPIDs(named: "Finder", in: before, fallbackToAllPIDs: true).isEmpty {
                return [
                    MaintenanceCommandStep(
                        executable: URL(fileURLWithPath: "/usr/bin/open"),
                        arguments: ["-a", "Finder"],
                        targetLabel: "Finder"
                    )
                ]
            }
            return [
                MaintenanceCommandStep(
                    executable: URL(fileURLWithPath: "/usr/bin/killall"),
                    arguments: ["Finder"],
                    targetLabel: "Finder"
                )
            ]

        case .dock:
            if runningPIDs(named: "Dock", in: before, fallbackToAllPIDs: true).isEmpty {
                return [
                    MaintenanceCommandStep(
                        executable: URL(fileURLWithPath: "/bin/launchctl"),
                        arguments: ["kickstart", "gui/\(uid)/com.apple.Dock.agent"],
                        targetLabel: "Dock"
                    )
                ]
            }
            return [
                MaintenanceCommandStep(
                    executable: URL(fileURLWithPath: "/usr/bin/killall"),
                    arguments: ["Dock"],
                    targetLabel: "Dock"
                )
            ]

        case .menuBar:
            let targets = action.targetProcessNames(osMajorVersion: osMajorVersion)
            let hasTelemetry = !before.processTelemetry.isEmpty
            var steps: [MaintenanceCommandStep] = []
            for target in targets {
                let isRunning: Bool
                if hasTelemetry {
                    isRunning = !runningPIDs(named: target, in: before, fallbackToAllPIDs: false).isEmpty
                } else {
                    // When only flat PIDs are available (e.g. legacy/synthetic evidence),
                    // treat empty processIDs as missing (never killall) and non-empty as running.
                    isRunning = !before.processIDs.isEmpty
                }
                if isRunning {
                    steps.append(
                        MaintenanceCommandStep(
                            executable: URL(fileURLWithPath: "/usr/bin/killall"),
                            arguments: [target],
                            targetLabel: target
                        )
                    )
                } else if let launchdLabel = userDomainLaunchdLabel(for: target) {
                    steps.append(
                        MaintenanceCommandStep(
                            executable: URL(fileURLWithPath: "/bin/launchctl"),
                            arguments: ["kickstart", "gui/\(uid)/\(launchdLabel)"],
                            targetLabel: target
                        )
                    )
                }
            }
            return steps
        }
    }

    private static func runningPIDs(
        named processName: String,
        in evidence: MaintenanceEvidence,
        fallbackToAllPIDs: Bool
    ) -> [Int32] {
        if !evidence.processTelemetry.isEmpty {
            return evidence.processTelemetry
                .filter { $0.processName == processName }
                .map(\.pid)
        }
        return fallbackToAllPIDs ? evidence.processIDs : []
    }

    private static func userDomainLaunchdLabel(for processName: String) -> String? {
        switch processName {
        case "Dock": return "com.apple.Dock.agent"
        case "SystemUIServer": return "com.apple.SystemUIServer.agent"
        case "ControlCenter": return "com.apple.controlcenter"
        default: return nil
        }
    }
}

public struct MaintenanceNativeSnapshot: Equatable, Sendable {
    public let capturedAt: Date
    public let probeSucceeded: Bool
    public let telemetryByProcessName: [String: [MaintenanceProcessTelemetry]]
    public let mdsStoresTelemetry: [MaintenanceProcessTelemetry]

    public init(
        capturedAt: Date = Date(),
        probeSucceeded: Bool,
        telemetryByProcessName: [String: [MaintenanceProcessTelemetry]],
        mdsStoresTelemetry: [MaintenanceProcessTelemetry] = []
    ) {
        self.capturedAt = capturedAt
        self.probeSucceeded = probeSucceeded
        self.telemetryByProcessName = telemetryByProcessName
        self.mdsStoresTelemetry = mdsStoresTelemetry
    }

    public func telemetry(for action: MaintenanceAction, osMajorVersion: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion) -> [MaintenanceProcessTelemetry] {
        switch action {
        case .quickLook:
            return MaintenanceAction.quickLookHelperProcessNames
                .sorted()
                .flatMap { telemetryByProcessName[$0] ?? [] }
        case .finder, .dock, .menuBar:
            return action.targetProcessNames(osMajorVersion: osMajorVersion)
                .flatMap { telemetryByProcessName[$0] ?? [] }
        }
    }
}

/// Zero-subprocess Darwin / `proc_pid_rusage` preflight probe sampling Finder,
/// Dock, SystemUIServer, ControlCenter, QuickLook helpers, and `mds_stores`.
public enum MaintenanceNativeProbe {
    private static let monitoredUserProcessNames: Set<String> = Set([
        "Finder",
        "Dock",
        "SystemUIServer",
        "ControlCenter"
    ]).union(MaintenanceAction.quickLookHelperProcessNames)

    private struct InitialSample {
        let pid: Int32
        let processName: String
        let ownerUserID: UInt32
        let footprintBytes: Int64
        let cpuTicks: UInt64?
    }

    public static func capture(
        sampleCPUWindowMilliseconds: UInt64 = 0,
        currentUserID: UInt32 = UInt32(Darwin.getuid())
    ) -> MaintenanceNativeSnapshot {
        let pids = LocalPortRadarScanner.allProcessIDs()
        guard !pids.isEmpty else {
            return MaintenanceNativeSnapshot(
                probeSucceeded: false,
                telemetryByProcessName: [:],
                mdsStoresTelemetry: []
            )
        }

        var userSamples: [InitialSample] = []
        var mdsSamples: [InitialSample] = []

        for pid in pids where pid > 0 {
            guard let bsd = LocalPortRadarScanner.bsdInfo(pid: pid) else { continue }
            let uid = UInt32(bsd.pbi_uid)
            let execPath = LocalPortRadarScanner.executablePath(pid: pid)
            let name = LocalPortRadarScanner.processName(pid: pid, executablePath: execPath)

            if name == "mds_stores" {
                let usage = rusageReading(pid: pid)
                mdsSamples.append(
                    InitialSample(
                        pid: pid,
                        processName: name,
                        ownerUserID: uid,
                        footprintBytes: usage.footprintBytes,
                        cpuTicks: usage.cpuTicks
                    )
                )
                continue
            }

            guard uid == currentUserID, monitoredUserProcessNames.contains(name) else {
                continue
            }
            let usage = rusageReading(pid: pid)
            userSamples.append(
                InitialSample(
                    pid: pid,
                    processName: name,
                    ownerUserID: uid,
                    footprintBytes: usage.footprintBytes,
                    cpuTicks: usage.cpuTicks
                )
            )
        }

        let startTimeNs = DispatchTime.now().uptimeNanoseconds
        var cpuPercentByPID: [Int32: Double] = [:]
        if sampleCPUWindowMilliseconds > 0, (!userSamples.isEmpty || !mdsSamples.isEmpty) {
            usleep(useconds_t(min(sampleCPUWindowMilliseconds, 500) * 1_000))
            let elapsedNs = DispatchTime.now().uptimeNanoseconds &- startTimeNs
            if elapsedNs > 0 {
                let timebase = machTimebase()
                for sample in userSamples + mdsSamples {
                    guard let startTicks = sample.cpuTicks,
                          let endTicks = rusageReading(pid: sample.pid).cpuTicks,
                          endTicks >= startTicks else { continue }
                    let deltaTicks = endTicks - startTicks
                    let cpuNs = (Double(deltaTicks) * Double(timebase.numer)) / Double(max(1, timebase.denom))
                    let percent = (cpuNs / Double(elapsedNs)) * 100.0
                    if percent.isFinite && percent >= 0 {
                        cpuPercentByPID[sample.pid] = min(percent, 10_000.0)
                    }
                }
            }
        }

        var byName: [String: [MaintenanceProcessTelemetry]] = [:]
        for sample in userSamples {
            let item = MaintenanceProcessTelemetry(
                processName: sample.processName,
                pid: sample.pid,
                physicalFootprintBytes: sample.footprintBytes,
                cpuPercent: cpuPercentByPID[sample.pid],
                ownerUserID: sample.ownerUserID
            )
            byName[sample.processName, default: []].append(item)
        }

        let mdsTelemetry = mdsSamples.map { sample in
            MaintenanceProcessTelemetry(
                processName: sample.processName,
                pid: sample.pid,
                physicalFootprintBytes: sample.footprintBytes,
                cpuPercent: cpuPercentByPID[sample.pid],
                ownerUserID: sample.ownerUserID
            )
        }

        return MaintenanceNativeSnapshot(
            capturedAt: Date(),
            probeSucceeded: true,
            telemetryByProcessName: byName,
            mdsStoresTelemetry: mdsTelemetry
        )
    }

    private static func rusageReading(pid: Int32) -> (footprintBytes: Int64, cpuTicks: UInt64?) {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: Optional<UnsafeMutableRawPointer>.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        guard result == 0 else { return (0, nil) }
        let rawFootprint = usage.ri_phys_footprint > 0 ? usage.ri_phys_footprint : usage.ri_resident_size
        let footprint = rawFootprint > UInt64(Int64.max) ? Int64.max : Int64(rawFootprint)
        let cpuTicks = usage.ri_user_time &+ usage.ri_system_time
        return (footprint, cpuTicks)
    }

    private static func machTimebase() -> mach_timebase_info_data_t {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        if info.denom == 0 {
            info.numer = 1
            info.denom = 1
        }
        return info
    }
}

public enum MaintenanceDiagnosticPolicy {
    public static let mdsStoresCPUThresholdPercent: Double = 80.0
    public static let mdsStoresMemoryThresholdBytes: Int64 = 2 * 1_024 * 1_024 * 1_024
    public static let quickLookHelperCountAnomalyThreshold = 8

    public static func assess(
        action: MaintenanceAction,
        nativeSnapshot: MaintenanceNativeSnapshot,
        osMajorVersion: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    ) -> MaintenanceEvidence {
        guard nativeSnapshot.probeSucceeded else {
            return assess(
                action: action,
                processIDs: [],
                readOnlyProbeSucceeded: nil,
                checkedAt: nativeSnapshot.capturedAt,
                osMajorVersion: osMajorVersion
            )
        }
        let telemetry = nativeSnapshot.telemetry(for: action, osMajorVersion: osMajorVersion)
        return assess(
            action: action,
            processIDs: telemetry.map(\.pid),
            readOnlyProbeSucceeded: true,
            checkedAt: nativeSnapshot.capturedAt,
            processTelemetry: telemetry,
            mdsStoresTelemetry: nativeSnapshot.mdsStoresTelemetry,
            quickLookInterfaceVerified: nil,
            osMajorVersion: osMajorVersion
        )
    }

    public static func assess(
        action: MaintenanceAction,
        processIDs: [Int32] = [],
        readOnlyProbeSucceeded: Bool?,
        checkedAt: Date = Date(),
        processTelemetry: [MaintenanceProcessTelemetry] = [],
        mdsStoresTelemetry: [MaintenanceProcessTelemetry] = [],
        quickLookInterfaceVerified: Bool? = nil,
        osMajorVersion: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    ) -> MaintenanceEvidence {
        let mdsNote = mdsStoresSupplementaryNote(
            action: action,
            mdsStoresTelemetry: mdsStoresTelemetry
        )

        switch action {
        case .quickLook:
            guard let readOnlyProbeSucceeded else {
                return MaintenanceEvidence(
                    action: action,
                    checkedAt: checkedAt,
                    state: .uncertain,
                    reasonCode: .quickLookProbeUncertain,
                    headline: "CleanNest 无法完成 Quick Look 只读检查。",
                    detail: "仍可由你确认重建缓存，但不能把未知状态写成已经诊断出故障。",
                    processTelemetry: processTelemetry,
                    supplementaryNote: mdsNote
                )
            }
            if !readOnlyProbeSucceeded {
                return MaintenanceEvidence(
                    action: action,
                    checkedAt: checkedAt,
                    state: .anomalyDetected,
                    reasonCode: .quickLookProbeFailed,
                    headline: "Quick Look 基础接口没有正常响应。",
                    detail: "重建缓存有明确依据；原文件不会被修改。",
                    processTelemetry: processTelemetry,
                    supplementaryNote: mdsNote
                )
            }

            if let hotHelper = processTelemetry.first(where: {
                isHighResource($0, action: .quickLook)
            }) {
                return MaintenanceEvidence(
                    action: action,
                    checkedAt: checkedAt,
                    state: .anomalyDetected,
                    reasonCode: .quickLookProcessHighResource,
                    headline: CoreText.format("%@（PID %@）资源占用异常（%@）。", "\(hotHelper.processName)", "\(hotHelper.pid)", "\(formatTelemetrySummary(hotHelper))"),
                    detail: "Quick Look 辅助进程内存或 CPU 偏高，重建预览缓存有明确依据；原文件不会被修改。",
                    processIDs: processTelemetry.map(\.pid),
                    processTelemetry: processTelemetry,
                    supplementaryNote: mdsNote
                )
            }
            if processTelemetry.count > quickLookHelperCountAnomalyThreshold {
                return MaintenanceEvidence(
                    action: action,
                    checkedAt: checkedAt,
                    state: .anomalyDetected,
                    reasonCode: .quickLookProcessHighResource,
                    headline: CoreText.format("检测到 %@ 个 Quick Look 辅助进程堆积。", "\(processTelemetry.count)"),
                    detail: "缩略图与预览工作进程数量偏多，重建预览缓存有明确依据；原文件不会被修改。",
                    processIDs: processTelemetry.map(\.pid),
                    processTelemetry: processTelemetry,
                    supplementaryNote: mdsNote
                )
            }
            if !processTelemetry.isEmpty {
                let totalFootprint = processTelemetry.reduce(Int64(0)) { $0 + $1.physicalFootprintBytes }
                return MaintenanceEvidence(
                    action: action,
                    checkedAt: checkedAt,
                    state: .noAnomalyDetected,
                    reasonCode: .quickLookResponsive,
                    headline: CoreText.format("Quick Look 辅助进程运行正常（%@ 个，占用 %@）。", "\(processTelemetry.count)", "\(CleanNestFormatting.memoryBytes(totalFootprint))"),
                    detail: "进程资源正常不等于某个文件的旧缩略图未过期；如按空格仍显示旧预览，可确认重建缓存。",
                    processIDs: processTelemetry.map(\.pid),
                    processTelemetry: processTelemetry,
                    supplementaryNote: mdsNote
                )
            }
            if quickLookInterfaceVerified == true {
                return MaintenanceEvidence(
                    action: action,
                    checkedAt: checkedAt,
                    state: .noAnomalyDetected,
                    reasonCode: .quickLookResponsive,
                    headline: "Quick Look 基础接口可以响应。",
                    detail: "这只能证明基础接口可用，不能判断你正在看的某个文件是否仍用了旧缩略图。",
                    supplementaryNote: mdsNote
                )
            }
            return MaintenanceEvidence(
                action: action,
                checkedAt: checkedAt,
                state: .noAnomalyDetected,
                reasonCode: .quickLookIdleNoActiveHelpers,
                headline: "未见活跃 Quick Look 辅助进程（仅完成进程快照采样）。",
                detail: "Quick Look 辅助进程由 macOS 按需拉起，本次仅确认无高负载或堆积进程，未直接测试预览接口响应；如按空格仍显示旧预览，可确认重建缓存。",
                supplementaryNote: mdsNote
            )

        case .finder, .dock, .menuBar:
            let targets = action.targetProcessNames(osMajorVersion: osMajorVersion)
            let displayTarget = targets.joined(separator: " / ")
            guard let readOnlyProbeSucceeded else {
                return MaintenanceEvidence(
                    action: action,
                    checkedAt: checkedAt,
                    state: .uncertain,
                    reasonCode: .processProbeUncertain,
                    headline: CoreText.format("无法读取 %@ 的进程状态。", "\(displayTarget)"),
                    detail: "CleanNest 不会假装已诊断；你仍可在了解影响后确认重启。",
                    supplementaryNote: mdsNote
                )
            }

            let resolvedPIDs = processTelemetry.isEmpty ? processIDs : processTelemetry.map(\.pid)
            if !readOnlyProbeSucceeded || resolvedPIDs.isEmpty {
                return MaintenanceEvidence(
                    action: action,
                    checkedAt: checkedAt,
                    state: .anomalyDetected,
                    reasonCode: .processMissing,
                    headline: CoreText.format("没有发现当前用户的 %@ 进程。", "\(displayTarget)"),
                    detail: "这是可验证的异常；执行时将安全拉起服务并复核新进程是否返回。",
                    supplementaryNote: mdsNote
                )
            }

            if !processTelemetry.isEmpty {
                let presentNames = Set(processTelemetry.map(\.processName))
                let missingTargets = targets.filter { !presentNames.contains($0) }
                if !missingTargets.isEmpty {
                    let missingText = missingTargets.joined(separator: " / ")
                    return MaintenanceEvidence(
                        action: action,
                        checkedAt: checkedAt,
                        state: .anomalyDetected,
                        reasonCode: .processPartialMissing,
                        headline: CoreText.format("没有发现当前用户的 %@ 进程。", "\(missingText)"),
                        detail: CoreText.format("其余相关服务正在运行，但缺少 %@；执行时将安全拉起缺失服务并重载关联组件。", "\(missingText)"),
                        processIDs: resolvedPIDs,
                        processTelemetry: processTelemetry,
                        supplementaryNote: mdsNote
                    )
                }

                if let hot = processTelemetry.first(where: { isHighResource($0, action: action) }) {
                    return MaintenanceEvidence(
                        action: action,
                        checkedAt: checkedAt,
                        state: .anomalyDetected,
                        reasonCode: .processHighResourceAnomaly,
                        headline: CoreText.format("%@（PID %@）资源占用异常（%@）。", "\(hot.processName)", "\(hot.pid)", "\(formatTelemetrySummary(hot))"),
                        detail: "该界面服务的 CPU 或物理内存占用明显偏高；确认重启后将复核新进程是否恢复。",
                        processIDs: resolvedPIDs,
                        processTelemetry: processTelemetry,
                        supplementaryNote: mdsNote
                    )
                }

                let summaryParts = targets.compactMap { target -> String? in
                    let items = processTelemetry.filter { $0.processName == target }
                    guard !items.isEmpty else { return nil }
                    let pidText = items.map { String($0.pid) }.joined(separator: ",")
                    return "\(target) \(pidText)"
                }
                let totalFootprint = processTelemetry.reduce(Int64(0)) { $0 + $1.physicalFootprintBytes }
                let headlineText = targets.count == 1
                    ? CoreText.format("%@ 正在运行（PID %@）。", "\(displayTarget)", "\(resolvedPIDs.sorted().map(String.init).joined(separator: ", "))")
                    : CoreText.format("%@ 正在运行。", "\(summaryParts.joined(separator: " · "))")
                let detailText = totalFootprint > 0
                    ? CoreText.format("当前物理内存约 %@。进程存在不等于界面一定响应；CleanNest 无法读取你的点击或窗口内容。", "\(CleanNestFormatting.memoryBytes(totalFootprint))")
                    : "进程存在不等于界面一定响应；CleanNest 无法读取你的点击或窗口内容。"
                return MaintenanceEvidence(
                    action: action,
                    checkedAt: checkedAt,
                    state: .noAnomalyDetected,
                    reasonCode: .processRunningNormal,
                    headline: headlineText,
                    detail: detailText,
                    processIDs: resolvedPIDs,
                    processTelemetry: processTelemetry,
                    supplementaryNote: mdsNote
                )
            }

            return MaintenanceEvidence(
                action: action,
                checkedAt: checkedAt,
                state: .noAnomalyDetected,
                reasonCode: .processRunningNormal,
                headline: CoreText.format("%@ 正在运行（PID %@）。", "\(displayTarget)", "\(resolvedPIDs.sorted().map(String.init).joined(separator: ", "))"),
                detail: "进程存在不等于界面一定响应；CleanNest 无法读取你的点击或窗口内容。",
                processIDs: resolvedPIDs,
                supplementaryNote: mdsNote
            )
        }
    }

    public struct TargetRecoveryAssessment: Equatable, Sendable {
        public let targetName: String
        public let beforePIDs: Set<Int32>
        public let afterPIDs: Set<Int32>

        public init(targetName: String, beforePIDs: Set<Int32>, afterPIDs: Set<Int32>) {
            self.targetName = targetName
            self.beforePIDs = beforePIDs
            self.afterPIDs = afterPIDs
        }

        /// True only when at least one post-run PID is running AND every prior PID
        /// for this target has exited (or the target was missing before and is now running).
        public var isRecovered: Bool {
            guard !afterPIDs.isEmpty else { return false }
            if beforePIDs.isEmpty { return true }
            return afterPIDs.isDisjoint(with: beforePIDs)
        }

        public var wasMissingBefore: Bool {
            beforePIDs.isEmpty
        }
    }

    public static func perTargetRecoveryAssessments(
        action: MaintenanceAction,
        before: MaintenanceEvidence,
        after: MaintenanceEvidence,
        osMajorVersion: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    ) -> [TargetRecoveryAssessment] {
        let targets = action.targetProcessNames(osMajorVersion: osMajorVersion)
        guard !targets.isEmpty else { return [] }

        let hasNamedTelemetry = !before.processTelemetry.isEmpty || !after.processTelemetry.isEmpty
        if hasNamedTelemetry {
            return targets.map { target in
                let beforePIDs = Set(before.processTelemetry.filter { $0.processName == target }.map(\.pid))
                let afterPIDs = Set(after.processTelemetry.filter { $0.processName == target }.map(\.pid))
                return TargetRecoveryAssessment(
                    targetName: target,
                    beforePIDs: beforePIDs,
                    afterPIDs: afterPIDs
                )
            }
        }

        // Legacy/flat-PID fallback when callers provide only `processIDs` without named telemetry.
        let displayTarget = targets.joined(separator: " / ")
        return [
            TargetRecoveryAssessment(
                targetName: displayTarget,
                beforePIDs: Set(before.processIDs),
                afterPIDs: Set(after.processIDs)
            )
        ]
    }

    public static func verify(
        action: MaintenanceAction,
        startedAt: Date,
        before: MaintenanceEvidence,
        after: MaintenanceEvidence,
        commandSucceeded: Bool,
        finishedAt: Date = Date(),
        commandSummary: String? = nil,
        osMajorVersion: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    ) -> MaintenanceRunRecord {
        let outcome: MaintenanceRunOutcome
        let reasonCode: MaintenanceRunReasonCode
        let summary: String
        let targetDisplay = action.targetProcessNames(osMajorVersion: osMajorVersion).joined(separator: " / ")

        if !commandSucceeded {
            outcome = .commandFailed
            reasonCode = .commandFailed
            summary = "命令没有成功完成；CleanNest 没有把它记录成修复。"
        } else if action == .quickLook {
            switch after.state {
            case .noAnomalyDetected:
                outcome = .basicVerificationPassed
                if after.reasonCode == .quickLookIdleNoActiveHelpers {
                    reasonCode = .quickLookCacheResetSnapshotClean
                    summary = "缓存重建命令已完成；进程快照未见异常或堆积的 Quick Look 辅助进程（未直接测试预览接口响应），请重新按空格确认目标文件的预览是否更新。"
                } else if !after.processTelemetry.isEmpty {
                    reasonCode = .quickLookBasicVerified
                    summary = "缓存重建命令已完成，活跃 Quick Look 辅助进程资源正常；请重新按空格确认目标文件的预览是否更新。"
                } else {
                    reasonCode = .quickLookBasicVerified
                    summary = "缓存重建命令已完成，Quick Look 基础接口也能响应；请重新按空格确认目标文件的预览是否更新。"
                }
            case .anomalyDetected:
                outcome = .notRecovered
                reasonCode = .quickLookNotRecovered
                summary = "缓存重建命令已完成，但 Quick Look 复核仍检出异常。"
            case .uncertain:
                outcome = .inconclusive
                reasonCode = .quickLookInconclusive
                summary = "缓存重建命令已完成，但自动复核无法确认结果。"
            }
        } else if after.state == .anomalyDetected {
            outcome = .notRecovered
            reasonCode = .processNotRecovered
            summary = "命令已完成，但预期服务没有在复核时间内返回。"
        } else if after.state == .noAnomalyDetected {
            let assessments = perTargetRecoveryAssessments(
                action: action,
                before: before,
                after: after,
                osMajorVersion: osMajorVersion
            )
            let recoveredTargets = assessments.filter(\.isRecovered)
            let unrecoveredTargets = assessments.filter { !$0.isRecovered }

            if !assessments.isEmpty, unrecoveredTargets.isEmpty {
                if assessments.allSatisfy(\.wasMissingBefore) {
                    outcome = .verifiedRecovered
                    reasonCode = .processRelaunchedFromMissing
                    summary = CoreText.format("缺失的 %@ 已重新拉起并恢复运行。", (targetDisplay.isEmpty ? "界面服务" : targetDisplay))
                } else {
                    outcome = .verifiedRecovered
                    reasonCode = .processReplacedWithNewPID
                    summary = CoreText.format("旧进程已退出，%@ 已以新 PID 恢复；如果画面仍卡住，请按恢复说明处理。", (targetDisplay.isEmpty ? "界面服务" : targetDisplay))
                }
            } else if !recoveredTargets.isEmpty, !unrecoveredTargets.isEmpty {
                let recoveredNames = recoveredTargets.map(\.targetName).joined(separator: " / ")
                let unrecoveredNames = unrecoveredTargets.map(\.targetName).joined(separator: " / ")
                outcome = .inconclusive
                reasonCode = .processPartiallyRecovered
                summary = CoreText.format("仅部分服务已换新（%@），%@ 仍保留旧进程 PID；若画面仍异常，请按恢复说明处理。", "\(recoveredNames)", "\(unrecoveredNames)")
            } else {
                outcome = .inconclusive
                reasonCode = .processUnchangedInconclusive
                summary = "命令已完成，但没有取得足以证明服务已换成新进程的证据。"
            }
        } else {
            outcome = .inconclusive
            reasonCode = .processUnchangedInconclusive
            summary = "命令已完成，但没有取得足以证明服务已换成新进程的证据。"
        }

        return MaintenanceRunRecord(
            action: action,
            startedAt: startedAt,
            finishedAt: finishedAt,
            before: before,
            after: after,
            commandSucceeded: commandSucceeded,
            outcome: outcome,
            reasonCode: reasonCode,
            summary: summary,
            commandSummary: commandSummary
        )
    }

    private static func isHighResource(
        _ item: MaintenanceProcessTelemetry,
        action: MaintenanceAction
    ) -> Bool {
        if item.physicalFootprintBytes >= action.memoryAnomalyThresholdBytes {
            return true
        }
        if let cpu = item.cpuPercent, cpu >= action.cpuAnomalyThresholdPercent {
            return true
        }
        return false
    }

    private static func formatTelemetrySummary(_ item: MaintenanceProcessTelemetry) -> String {
        var parts: [String] = []
        if let cpu = item.cpuPercent {
            parts.append(String(format: "CPU %.0f%%", cpu))
        }
        if item.physicalFootprintBytes > 0 {
            parts.append(CleanNestFormatting.memoryBytes(item.physicalFootprintBytes))
        }
        return parts.isEmpty ? "PID \(item.pid)" : parts.joined(separator: " · ")
    }

    private static func mdsStoresSupplementaryNote(
        action: MaintenanceAction,
        mdsStoresTelemetry: [MaintenanceProcessTelemetry]
    ) -> String? {
        guard action == .finder || action == .quickLook else { return nil }
        guard let hot = mdsStoresTelemetry.first(where: {
            ($0.cpuPercent ?? 0) >= mdsStoresCPUThresholdPercent
                || $0.physicalFootprintBytes >= mdsStoresMemoryThresholdBytes
        }) else {
            return nil
        }
        return CoreText.format("附注：Spotlight 索引进程 mds_stores（PID %@）当前负载偏高（%@），可能同时影响文件预览或访达刷新。", "\(hot.pid)", "\(formatTelemetrySummary(hot))")
    }
}

public enum MaintenanceBatchDiagnosticOutcome: Equatable, Sendable {
    case noAnomalyDetected
    case uncertainOnly(uncertainCount: Int)
    case anomalyDetected(anomalyCount: Int, uncertainCount: Int)
}

public struct MaintenanceBatchDiagnosticSummary: Equatable, Sendable {
    public let totalCount: Int
    public let anomalyCount: Int
    public let uncertainCount: Int
    public let outcome: MaintenanceBatchDiagnosticOutcome

    public init(
        totalCount: Int,
        anomalyCount: Int,
        uncertainCount: Int,
        outcome: MaintenanceBatchDiagnosticOutcome
    ) {
        self.totalCount = totalCount
        self.anomalyCount = anomalyCount
        self.uncertainCount = uncertainCount
        self.outcome = outcome
    }

    public static func summarize(_ evidences: [MaintenanceEvidence]) -> MaintenanceBatchDiagnosticSummary {
        var anomalyCount = 0
        var uncertainCount = 0
        for evidence in evidences {
            switch evidence.state {
            case .anomalyDetected:
                anomalyCount += 1
            case .uncertain:
                uncertainCount += 1
            case .noAnomalyDetected:
                break
            }
        }
        let outcome: MaintenanceBatchDiagnosticOutcome
        if anomalyCount > 0 {
            outcome = .anomalyDetected(anomalyCount: anomalyCount, uncertainCount: uncertainCount)
        } else if uncertainCount > 0 {
            outcome = .uncertainOnly(uncertainCount: uncertainCount)
        } else {
            outcome = .noAnomalyDetected
        }
        return MaintenanceBatchDiagnosticSummary(
            totalCount: evidences.count,
            anomalyCount: anomalyCount,
            uncertainCount: uncertainCount,
            outcome: outcome
        )
    }
}

public enum MaintenanceHistoryPersistence {
    public static let maximumRecords = 40

    public static func load(from url: URL) throws -> [MaintenanceRunRecord] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return Array(try decoder.decode([MaintenanceRunRecord].self, from: Data(contentsOf: url)).prefix(maximumRecords))
    }

    public static func save(_ records: [MaintenanceRunRecord], to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(Array(records.prefix(maximumRecords)))
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
    }
}

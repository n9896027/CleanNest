import CleanNestCore
import Darwin
import Foundation

// MARK: - Reaper Result & Verification Contracts

public enum OrphanProcessReapOutcome: Equatable, Sendable {
    case terminated
    case stillRunning
    case identityChanged
    case notOrphanedAnymore
    case refused(String)

    public var isTerminated: Bool {
        if case .terminated = self { return true }
        return false
    }
}

public struct OrphanProcessLiveIdentity: Equatable, Sendable {
    public let pid: Int32
    public let parentPID: Int32
    public let ownerUserID: UInt32
    public let flags: UInt32
    public let startSeconds: UInt64
    public let startMicroseconds: UInt64
    public let processName: String
    /// Raw live executable path returned by `proc_pidpath` (compared in memory
    /// against the target's redacted path and SHA-256 fingerprint, never persisted).
    public let executablePath: String?
    public let hasControllingTTY: Bool
    public let hasActiveParentPipe: Bool

    public init(
        pid: Int32,
        parentPID: Int32,
        ownerUserID: UInt32,
        flags: UInt32 = 0,
        startSeconds: UInt64,
        startMicroseconds: UInt64 = 0,
        processName: String,
        executablePath: String?,
        hasControllingTTY: Bool = false,
        hasActiveParentPipe: Bool = false
    ) {
        self.pid = pid
        self.parentPID = parentPID
        self.ownerUserID = ownerUserID
        self.flags = flags
        self.startSeconds = startSeconds
        self.startMicroseconds = startMicroseconds
        self.processName = processName
        self.executablePath = executablePath
        self.hasControllingTTY = hasControllingTTY
        self.hasActiveParentPipe = hasActiveParentPipe
    }
}

public struct OrphanProcessReapPreviewItem: Identifiable, Equatable, Sendable {
    public let node: AgentProcessNode
    public let isEligible: Bool
    public let refusalReason: String?

    public var id: String { node.id }

    public init(node: AgentProcessNode, isEligible: Bool, refusalReason: String?) {
        self.node = node
        self.isEligible = isEligible
        self.refusalReason = refusalReason
    }
}

public struct OrphanProcessReapPreview: Equatable, Sendable {
    public let items: [OrphanProcessReapPreviewItem]
    public let eligibleCount: Int
    public let refusedCount: Int
    public let estimatedReclaimableBytes: Int64

    public init(items: [OrphanProcessReapPreviewItem]) {
        self.items = items
        self.eligibleCount = items.filter(\.isEligible).count
        self.refusedCount = items.count - self.eligibleCount
        self.estimatedReclaimableBytes = items
            .filter(\.isEligible)
            .reduce(0) { $0 + max(0, $1.node.physicalFootprintBytes) }
    }

    public var formattedEstimatedMemory: String {
        CleanNestFormatting.memoryBytes(estimatedReclaimableBytes)
    }
}

public struct OrphanProcessReapItemResult: Identifiable, Equatable, Sendable {
    public let node: AgentProcessNode
    public let outcome: OrphanProcessReapOutcome
    public let usedForceKill: Bool
    public let wasAlreadyExited: Bool
    public let detail: String

    public var id: String { node.id }

    public init(
        node: AgentProcessNode,
        outcome: OrphanProcessReapOutcome,
        usedForceKill: Bool = false,
        wasAlreadyExited: Bool = false,
        detail: String
    ) {
        self.node = node
        self.outcome = outcome
        self.usedForceKill = usedForceKill
        self.wasAlreadyExited = wasAlreadyExited
        self.detail = detail
    }
}

public struct OrphanProcessReapBatchResult: Equatable, Sendable {
    public let startedAt: Date
    public let completedAt: Date
    public let results: [OrphanProcessReapItemResult]
    public let activityEntry: ActivityEntry

    public init(
        startedAt: Date,
        completedAt: Date,
        results: [OrphanProcessReapItemResult],
        activityEntry: ActivityEntry
    ) {
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.results = results
        self.activityEntry = activityEntry
    }

    public var terminatedCount: Int {
        results.filter { $0.outcome == .terminated }.count
    }

    public var stillRunningCount: Int {
        results.filter { $0.outcome == .stillRunning }.count
    }

    public var identityChangedCount: Int {
        results.filter { $0.outcome == .identityChanged }.count
    }

    public var notOrphanedAnymoreCount: Int {
        results.filter { $0.outcome == .notOrphanedAnymore }.count
    }

    public var refusedCount: Int {
        results.filter {
            if case .refused = $0.outcome { return true }
            return false
        }.count
    }

    public var reclaimedFootprintBytes: Int64 {
        results
            .filter { $0.outcome == .terminated }
            .reduce(0) { $0 + max(0, $1.node.physicalFootprintBytes) }
    }
}

// MARK: - Controlled Fail-Closed Orphan Process Reaper

/// Fail-closed reaper for user-confirmed `.orphanedCandidate` MCP / agent worker
/// / headless browser processes.
///
/// This module is linked ONLY by the interactive GUI target and test target;
/// read-only `CleanNestCLI` and `CleanNestMCP` deliberately do not depend on
/// `CleanNestMutation`.
public struct OrphanProcessReaper: Sendable {
    public typealias LiveProcessLookup = @Sendable (Int32) -> OrphanProcessLiveIdentity?
    /// Sends a POSIX signal to `pid`. Returns `0` on success, or positive `errno` on failure.
    public typealias SignalSender = @Sendable (Int32, Int32) -> Int32
    public typealias SleepHandler = @Sendable (UInt64) -> Void

    public static let defaultGracefulWaitNanoseconds: UInt64 = 1_500_000_000 // 1.5s
    public static let defaultPollIntervalNanoseconds: UInt64 = 50_000_000   // 50ms
    public static let defaultForceKillVerifyNanoseconds: UInt64 = 500_000_000 // 0.5s

    private let currentUserID: UInt32
    private let currentProcessID: Int32
    private let protectedAncestorPIDs: Set<Int32>
    private let homeDirectory: String
    private let gracefulWaitNanoseconds: UInt64
    private let pollIntervalNanoseconds: UInt64
    private let forceKillVerifyNanoseconds: UInt64
    private let liveProcessLookup: LiveProcessLookup
    private let signalSender: SignalSender
    private let sleepHandler: SleepHandler

    public init(
        currentUserID: UInt32 = UInt32(getuid()),
        currentProcessID: Int32 = getpid(),
        protectedAncestorPIDs: Set<Int32>? = nil,
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path,
        gracefulWaitNanoseconds: UInt64 = OrphanProcessReaper.defaultGracefulWaitNanoseconds,
        pollIntervalNanoseconds: UInt64 = OrphanProcessReaper.defaultPollIntervalNanoseconds,
        forceKillVerifyNanoseconds: UInt64 = OrphanProcessReaper.defaultForceKillVerifyNanoseconds,
        liveProcessLookup: LiveProcessLookup? = nil,
        signalSender: SignalSender? = nil,
        sleepHandler: SleepHandler? = nil
    ) {
        self.currentUserID = currentUserID
        self.currentProcessID = currentProcessID
        self.protectedAncestorPIDs = protectedAncestorPIDs
            ?? AgentProcessSafetyGuard.ancestorPIDs(startingAt: currentProcessID)
        self.homeDirectory = homeDirectory
        self.gracefulWaitNanoseconds = max(50_000_000, gracefulWaitNanoseconds)
        self.pollIntervalNanoseconds = max(1_000_000, pollIntervalNanoseconds)
        self.forceKillVerifyNanoseconds = max(50_000_000, forceKillVerifyNanoseconds)
        self.liveProcessLookup = liveProcessLookup ?? { Self.defaultLiveProcessLookup(pid: $0) }
        self.signalSender = signalSender ?? { Self.defaultSignalSender(pid: $0, signal: $1) }
        self.sleepHandler = sleepHandler ?? { Self.defaultSleepHandler(nanoseconds: $0) }
    }

    /// Generates a confirmation-sheet preview for user-selected nodes before
    /// sending any signal.
    public func preview(for nodes: [AgentProcessNode]) -> OrphanProcessReapPreview {
        let items = nodes.map { node -> OrphanProcessReapPreviewItem in
            if let refusal = staticRefusalReason(for: node) {
                return OrphanProcessReapPreviewItem(
                    node: node,
                    isEligible: false,
                    refusalReason: refusal
                )
            }
            return OrphanProcessReapPreviewItem(
                node: node,
                isEligible: true,
                refusalReason: nil
            )
        }
        return OrphanProcessReapPreview(items: items)
    }

    /// Reaps a single user-confirmed orphan node after strict fail-closed
    /// 4-tuple `(pid, startSeconds, ownerUserID, executablePath)` and `ppid == 1`
    /// verification. Never sends `SIGKILL` unless `allowForceKill == true`.
    public func reap(
        _ node: AgentProcessNode,
        allowForceKill: Bool = false
    ) -> OrphanProcessReapItemResult {
        // 1. Static guardrails (fail-closed before touching the kernel).
        if let reason = staticRefusalReason(for: node) {
            return OrphanProcessReapItemResult(
                node: node,
                outcome: .refused(reason),
                detail: reason
            )
        }

        // 2. Live kernel re-verification immediately before SIGTERM.
        guard let initialLive = liveProcessLookup(node.pid) else {
            return OrphanProcessReapItemResult(
                node: node,
                outcome: .terminated,
                wasAlreadyExited: true,
                detail: "进程 \(node.displayName) (PID \(node.pid)) 在回收前已自行退出。"
            )
        }

        if let preCheckFailure = validateLiveProcess(expected: node, observed: initialLive) {
            return preCheckFailure
        }

        // 3. Send graceful SIGTERM.
        let termError = signalSender(node.pid, SIGTERM)
        if termError == ESRCH {
            return OrphanProcessReapItemResult(
                node: node,
                outcome: .terminated,
                wasAlreadyExited: true,
                detail: "进程 \(node.displayName) (PID \(node.pid)) 已退出。"
            )
        }
        if termError != 0 {
            let reason = signalFailureMessage(errnoCode: termError, signalName: "SIGTERM")
            return OrphanProcessReapItemResult(
                node: node,
                outcome: .refused(reason),
                detail: reason
            )
        }

        // 4. Wait up to 1.5s polling for clean exit while continuously guarding against PID reuse.
        let gracefulPollCount = max(1, Int(gracefulWaitNanoseconds / pollIntervalNanoseconds))
        for _ in 0..<gracefulPollCount {
            sleepHandler(pollIntervalNanoseconds)
            guard let observed = liveProcessLookup(node.pid) else {
                return OrphanProcessReapItemResult(
                    node: node,
                    outcome: .terminated,
                    detail: "已通过 SIGTERM 优雅结束 \(node.displayName) (PID \(node.pid))，释放约 \(node.formattedMemory) 物理内存。"
                )
            }
            if !matchesFourTuple(expected: node, live: observed) {
                return OrphanProcessReapItemResult(
                    node: node,
                    outcome: .identityChanged,
                    detail: "等待退出期间检测到 PID \(node.pid) 身份已发生变化，已中止后续操作。"
                )
            }
            if observed.parentPID != 1 || observed.hasControllingTTY || observed.hasActiveParentPipe {
                return OrphanProcessReapItemResult(
                    node: node,
                    outcome: .notOrphanedAnymore,
                    detail: "PID \(node.pid) 不再满足孤儿条件，已停止后续回收。"
                )
            }
        }

        // 5. Still running after 1.5s. Only send SIGKILL when explicitly authorized by second confirmation.
        guard allowForceKill else {
            return OrphanProcessReapItemResult(
                node: node,
                outcome: .stillRunning,
                detail: "已向 \(node.displayName) (PID \(node.pid)) 发送 SIGTERM，等待 1.5 秒后仍在运行；未启用超时强制结束，保持未强杀。"
            )
        }

        // 6. Re-verify exact 4-tuple + orphan status immediately before SIGKILL to prevent TOCTOU PID reuse.
        guard let preKillLive = liveProcessLookup(node.pid) else {
            return OrphanProcessReapItemResult(
                node: node,
                outcome: .terminated,
                detail: "进程 \(node.displayName) (PID \(node.pid)) 已在强制结束前退出。"
            )
        }
        if let preKillFailure = validateLiveProcess(expected: node, observed: preKillLive) {
            return preKillFailure
        }

        let killError = signalSender(node.pid, SIGKILL)
        if killError == ESRCH {
            return OrphanProcessReapItemResult(
                node: node,
                outcome: .terminated,
                usedForceKill: true,
                detail: "进程 \(node.displayName) (PID \(node.pid)) 已退出。"
            )
        }
        if killError != 0 {
            let reason = signalFailureMessage(errnoCode: killError, signalName: "SIGKILL")
            return OrphanProcessReapItemResult(
                node: node,
                outcome: .refused(reason),
                usedForceKill: true,
                detail: reason
            )
        }

        let verifyPolls = max(1, Int(forceKillVerifyNanoseconds / pollIntervalNanoseconds))
        for _ in 0..<verifyPolls {
            sleepHandler(pollIntervalNanoseconds)
            guard let observed = liveProcessLookup(node.pid) else {
                return OrphanProcessReapItemResult(
                    node: node,
                    outcome: .terminated,
                    usedForceKill: true,
                    detail: "经用户二次确认后已强制结束 \(node.displayName) (PID \(node.pid))，释放约 \(node.formattedMemory) 物理内存。"
                )
            }
            if !matchesFourTuple(expected: node, live: observed) {
                return OrphanProcessReapItemResult(
                    node: node,
                    outcome: .identityChanged,
                    usedForceKill: true,
                    detail: "强制结束后检测到 PID \(node.pid) 已被其他进程复用。"
                )
            }
        }

        return OrphanProcessReapItemResult(
            node: node,
            outcome: .stillRunning,
            usedForceKill: true,
            detail: "已发送 SIGKILL，但 \(node.displayName) (PID \(node.pid)) 仍未退出（可能处于内核不可中断等待态）。"
        )
    }

    /// Reaps a batch of user-confirmed orphan nodes sequentially and produces
    /// a sanitized `ActivityEntry` audit record.
    public func reap(
        nodes: [AgentProcessNode],
        allowForceKill: Bool = false,
        now: () -> Date = Date.init
    ) -> OrphanProcessReapBatchResult {
        let startedAt = now()
        var results: [OrphanProcessReapItemResult] = []
        results.reserveCapacity(nodes.count)
        var seenIDs = Set<String>()

        for node in nodes where seenIDs.insert(node.id).inserted {
            results.append(reap(node, allowForceKill: allowForceKill))
        }

        let completedAt = now()
        let entry = makeActivityEntry(results: results, completedAt: completedAt)
        return OrphanProcessReapBatchResult(
            startedAt: startedAt,
            completedAt: completedAt,
            results: results,
            activityEntry: entry
        )
    }

    /// Runs batch reaping off `MainActor` for SwiftUI callers.
    public func reapAsync(
        nodes: [AgentProcessNode],
        allowForceKill: Bool = false
    ) async -> OrphanProcessReapBatchResult {
        let reaper = self
        return await Task.detached(priority: .userInitiated) {
            reaper.reap(nodes: nodes, allowForceKill: allowForceKill)
        }.value
    }

    // MARK: - Verification & Safety Rules

    private func staticRefusalReason(for node: AgentProcessNode) -> String? {
        guard node.disposition == .orphanedCandidate else {
            return "该进程当前状态为「\(node.disposition.displayName)」，非孤儿候选进程，拒绝结束。"
        }
        guard node.role != .agentHost else {
            return "宿主应用进程受保护，禁止通过孤儿回收器结束。"
        }
        guard node.pid > 1 else {
            return "这是 macOS 核心进程（PID <= 1），禁止结束。"
        }
        guard node.pid != currentProcessID else {
            return "这是 CleanNest 自身进程，禁止结束。"
        }
        guard !protectedAncestorPIDs.contains(node.pid) else {
            return "这是启动 CleanNest 的上级祖先进程，禁止结束。"
        }
        guard node.ownerUserID == currentUserID else {
            return "该进程不属于当前登录用户，CleanNest 拒绝发送信号。"
        }
        guard node.launchAgentLabel == nil else {
            return "该进程由 LaunchAgent 托管，请前往守护服务管理，不通过孤儿回收器结束。"
        }
        guard let execPath = node.executablePath, !execPath.isEmpty else {
            return "缺少可执行文件路径证据，无法校验四元组防 PID 复用，拒绝结束。"
        }
        guard !AgentProcessSafetyGuard.isCriticalSystemProcess(
            name: node.name,
            executablePath: execPath
        ) else {
            return "这是 macOS 关键系统组件，禁止结束。"
        }
        return nil
    }

    private func validateLiveProcess(
        expected: AgentProcessNode,
        observed: OrphanProcessLiveIdentity
    ) -> OrphanProcessReapItemResult? {
        if observed.pid <= 1 || observed.pid == currentProcessID || protectedAncestorPIDs.contains(observed.pid) {
            let reason = "实时复核命中受保护的自身或核心进程，已拒绝结束。"
            return OrphanProcessReapItemResult(node: expected, outcome: .refused(reason), detail: reason)
        }
        if observed.flags & UInt32(PROC_FLAG_SYSTEM) != 0 {
            let reason = "实时复核发现该进程带有 macOS 系统进程标记，已拒绝结束。"
            return OrphanProcessReapItemResult(node: expected, outcome: .refused(reason), detail: reason)
        }
        if AgentProcessSafetyGuard.isCriticalSystemProcess(
            name: observed.processName,
            executablePath: observed.executablePath
        ) {
            let reason = "实时复核命中 macOS 关键系统组件，已拒绝结束。"
            return OrphanProcessReapItemResult(node: expected, outcome: .refused(reason), detail: reason)
        }

        // Exact 4-tuple check: (pid, startSeconds, ownerUserID, executablePath)
        guard matchesFourTuple(expected: expected, live: observed) else {
            return OrphanProcessReapItemResult(
                node: expected,
                outcome: .identityChanged,
                detail: "实时四元组复核失败（PID \(expected.pid) 启动时间、所属用户或可执行路径已变更），已安全中止。"
            )
        }

        // Re-verify owner after 4-tuple match as defense-in-depth.
        guard observed.ownerUserID == currentUserID else {
            let reason = "进程所属用户非当前登录用户，已拒绝结束。"
            return OrphanProcessReapItemResult(node: expected, outcome: .refused(reason), detail: reason)
        }

        // Re-verify orphan invariants: must STILL have ppid == 1, no controlling TTY, no active parent pipe.
        guard observed.parentPID == 1,
              !observed.hasControllingTTY,
              !observed.hasActiveParentPipe else {
            let detail: String
            if observed.parentPID != 1 {
                detail = "实时复核发现 PID \(expected.pid) 的父进程为 \(observed.parentPID)（非 launchd），已取消回收。"
            } else if observed.hasControllingTTY {
                detail = "实时复核发现 PID \(expected.pid) 仍关联活跃控制终端（TTY），已取消回收。"
            } else {
                detail = "实时复核发现 PID \(expected.pid) 仍有活跃父管道连接，已取消回收。"
            }
            return OrphanProcessReapItemResult(
                node: expected,
                outcome: .notOrphanedAnymore,
                detail: detail
            )
        }

        return nil
    }

    private func matchesFourTuple(
        expected: AgentProcessNode,
        live: OrphanProcessLiveIdentity
    ) -> Bool {
        guard live.pid == expected.pid,
              live.startSeconds == expected.startSeconds,
              live.ownerUserID == expected.ownerUserID else {
            return false
        }
        if expected.startMicroseconds != 0 && live.startMicroseconds != 0
            && live.startMicroseconds != expected.startMicroseconds {
            return false
        }
        guard let expectedRedactedPath = expected.executablePath,
              !expectedRedactedPath.isEmpty,
              let liveRawPath = live.executablePath,
              !liveRawPath.isEmpty else {
            return false
        }
        let liveRedactedPath = CommandArgumentRedactor.redactPath(
            liveRawPath,
            homeDirectory: homeDirectory
        )
        guard liveRedactedPath == expectedRedactedPath else {
            return false
        }
        if let expectedFingerprint = expected.executablePathFingerprint {
            guard AgentProcessPathFingerprint.sha256(liveRawPath) == expectedFingerprint else {
                return false
            }
        }
        return true
    }

    private func signalFailureMessage(errnoCode: Int32, signalName: String) -> String {
        switch errnoCode {
        case EPERM:
            return "当前用户没有权限向该进程发送 \(signalName)。"
        default:
            let message = String(cString: strerror(errnoCode))
            return "发送 \(signalName) 失败：\(message)"
        }
    }

    private func makeActivityEntry(
        results: [OrphanProcessReapItemResult],
        completedAt: Date
    ) -> ActivityEntry {
        let terminated = results.filter { $0.outcome == .terminated }
        let stillRunning = results.filter { $0.outcome == .stillRunning }
        let reclaimedBytes = terminated.reduce(Int64(0)) { $0 + max(0, $1.node.physicalFootprintBytes) }
        let notTerminatedCount = results.count - terminated.count

        let receipt = ExecutionBatchReceipt(
            items: results.map { item in
                let state: ExecutionItemState
                switch item.outcome {
                case .terminated: state = .succeeded
                case .stillRunning: state = .indeterminate
                case .identityChanged, .notOrphanedAnymore, .refused: state = .skipped
                }
                return ExecutionItemReceipt(
                    targetID: item.node.id,
                    displayName: item.node.displayName,
                    consequence: .sessionInterruption,
                    state: state,
                    reason: item.detail
                )
            }
        )
        let outcome: ActivityEntry.Outcome = receipt.activityOutcome

        var parts: [String] = []
        if !terminated.isEmpty {
            let names = terminated.prefix(3).map { "\($0.node.displayName) (PID \($0.node.pid))" }.joined(separator: "、")
            let suffix = terminated.count > 3 ? " 等 \(terminated.count) 个" : ""
            parts.append("共计划 \(results.count) 个，已回收 \(names)\(suffix)，释放约 \(CleanNestFormatting.memoryBytes(reclaimedBytes)) 物理内存")
        }
        if !stillRunning.isEmpty {
            parts.append("另有 \(stillRunning.count) 个在温和退出后仍运行待核对（共计划 \(results.count) 个）")
        }
        let skippedOnlyCount = notTerminatedCount - stillRunning.count
        if skippedOnlyCount > 0 {
            parts.append("\(skippedOnlyCount) 个未终止（身份变更、非孤儿或受安全策略拒绝）")
        }
        if parts.isEmpty {
            parts.append("未选择可回收的孤儿进程")
        }

        let detail = CommandArgumentRedactor.redact(
            string: parts.joined(separator: "；") + "。",
            homeDirectory: homeDirectory
        )

        return ActivityEntry(
            date: completedAt,
            title: "回收孤儿 MCP / Agent 进程",
            detail: detail,
            outcome: outcome,
            affectedItems: results.count,
            bytes: reclaimedBytes,
            category: .other
        )
    }

    // MARK: - Default Live Darwin Implementations

    private static func defaultLiveProcessLookup(pid: Int32) -> OrphanProcessLiveIdentity? {
        guard pid > 0, let info = AgentProcessDarwinProbe.bsdInfo(pid: pid) else {
            return nil
        }
        let path = AgentProcessDarwinProbe.executablePath(pid: pid)
        let name = AgentProcessDarwinProbe.processName(pid: pid, executablePath: path)
        let hasTTY = AgentProcessDarwinProbe.hasActiveControllingTTY(
            controllingTTYDevice: info.e_tdev,
            controllingTTYProcessGroupID: info.e_tpgid
        )
        let hasPipe = AgentProcessDarwinProbe.hasActiveExternalStdioPipe(pid: pid)

        return OrphanProcessLiveIdentity(
            pid: pid,
            parentPID: Int32(bitPattern: info.pbi_ppid),
            ownerUserID: UInt32(info.pbi_uid),
            flags: info.pbi_flags,
            startSeconds: info.pbi_start_tvsec,
            startMicroseconds: info.pbi_start_tvusec,
            processName: name,
            executablePath: path,
            hasControllingTTY: hasTTY,
            hasActiveParentPipe: hasPipe
        )
    }

    private static func defaultSignalSender(pid: Int32, signal: Int32) -> Int32 {
        errno = 0
        return Darwin.kill(pid, signal) == 0 ? 0 : errno
    }

    private static func defaultSleepHandler(nanoseconds: UInt64) {
        let microseconds = max(1, min(nanoseconds / 1_000, UInt64(useconds_t.max)))
        usleep(useconds_t(microseconds))
    }
}

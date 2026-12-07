import Darwin
import Foundation
import os
import Security

// MARK: - Public DTOs

public enum AutomationPrecheckState: String, Codable, Hashable, Sendable {
    case gated
    case missingPrecheck
    case notApplicable
    case uncertain
}

public enum AutomationPrecheckReason: String, Codable, Hashable, Sendable {
    case unrecognizedSchedule
}

public struct AutomationPrecheckFinding: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let displayName: String
    public let minimumIntervalSeconds: Int?
    public let state: AutomationPrecheckState
    public let reasons: [AutomationPrecheckReason]

    public init(
        id: String,
        displayName: String,
        minimumIntervalSeconds: Int?,
        state: AutomationPrecheckState,
        reasons: [AutomationPrecheckReason] = []
    ) {
        self.id = id
        self.displayName = displayName
        self.minimumIntervalSeconds = minimumIntervalSeconds
        self.state = state
        self.reasons = reasons
    }
}

public enum AutomationInventoryAvailability: String, Codable, Hashable, Sendable {
    case available
    case orcaNotInstalled
    case untrustedExecutable
    case commandFailed
    case malformedOutput
}

public struct AutomationPrecheckReport: Codable, Equatable, Sendable {
    public let capturedAt: Date
    public let availability: AutomationInventoryAvailability
    public let findings: [AutomationPrecheckFinding]

    public var missingPrecheckCount: Int {
        findings.filter { $0.state == .missingPrecheck }.count
    }

    public init(
        capturedAt: Date = Date(),
        availability: AutomationInventoryAvailability,
        findings: [AutomationPrecheckFinding]
    ) {
        self.capturedAt = capturedAt
        self.availability = availability
        self.findings = findings
    }
}

// MARK: - Precheck Template Generator (Pure Text, Zero Disk I/O)

public enum AutomationPrecheckTemplate {
    private static let shellTemplate = """
#!/bin/sh
# 零 Token 状态指纹门禁：状态没变就跳过本次唤醒。
# 用法：把 PROBE 换成能代表“有没有新活”的只读命令，再把本脚本路径填进 --precheck。
set -eu
STATE_DIR="$HOME/.orca/ade-precheck-state"
STATE_FILE="$STATE_DIR/__STATE_KEY__.sha256"
mkdir -p "$STATE_DIR"

probe() {
  # 示例：gh pr list --json number,updatedAt
  PROBE
}

# 探针失败时放行，宁可多跑一次，也不让自动化静默失效
if ! raw="$(probe 2>/dev/null)"; then
  echo "precheck: probe failed, running anyway" >&2
  exit 0
fi

# 去掉相对时间与时间戳漂移，避免“3 分钟前”这类文本让指纹每次都变
normalized="$(printf '%s' "$raw" \\
  | sed -E 's/[0-9]+ (second|minute|hour|day|week|month|year)s? ago/<rel>/g' \\
  | sed -E 's/[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]+(Z|[+-][0-9:]+)?/<ts>/g')"
current="$(printf '%s' "$normalized" | /usr/bin/shasum -a 256 | cut -d' ' -f1)"
previous="$(cat "$STATE_FILE" 2>/dev/null || true)"

if [ "$current" = "$previous" ]; then
  exit 1          # 状态未变：跳过
fi
TMP_FILE="$(mktemp "${STATE_FILE}.tmp.XXXXXXXXXX")"
trap 'rm -f "${TMP_FILE:-}"' EXIT HUP INT TERM
printf '%s\\n' "$current" > "$TMP_FILE" && mv -f "$TMP_FILE" "$STATE_FILE"
trap - EXIT HUP INT TERM
exit 0            # 状态有变或首次运行：继续
"""

    /// Pure function returning shell script text for a state-fingerprint precheck gate.
    /// Never persists anything to disk and never executes external commands.
    public static func fingerprintGate(stateKey: String) -> String {
        let sanitized = sanitizeStateKey(stateKey)
        return shellTemplate.replacingOccurrences(of: "__STATE_KEY__", with: sanitized)
    }

    internal static func sanitizeStateKey(_ raw: String) -> String {
        var filtered = String()
        filtered.reserveCapacity(min(raw.count, 80))
        for scalar in raw.unicodeScalars {
            let v = scalar.value
            let isASCIIAlphaNum =
                (v >= 0x30 && v <= 0x39)
                || (v >= 0x41 && v <= 0x5A)
                || (v >= 0x61 && v <= 0x7A)
            if isASCIIAlphaNum || v == 0x5F || v == 0x2D {
                filtered.unicodeScalars.append(scalar)
                if filtered.count >= 80 {
                    break
                }
            }
        }
        return filtered.isEmpty ? "default" : filtered
    }
}

// MARK: - Advisor

/// Strictly read-only advisor for detecting hourly-or-faster Orca automations
/// that lack a `--precheck` gate.
public struct AutomationPrecheckAdvisor: Sendable {
    public static let orcaExecutablePath = "/Applications/Orca.app/Contents/Resources/bin/orca"
    public static let orcaArguments: [String] = ["automations", "list", "--json"]
    public static let defaultTimeout: TimeInterval = 3.0
    public static let maximumStdoutBytes: Int = 1_048_576
    public static let highFrequencyThresholdSeconds: Int = 3_600

    private static let readChunkBytes: Int = 16_384
    private static let maximumJSONNestingDepth: Int = 64
    private static let maximumScheduleIntervalSeconds: Int = 3_153_600_000 // 100 years
    private static let maximumCronStep: Int = 10_000
    private static let orcaBundleRequirementString =
        "anchor apple generic and identifier \"com.stablyai.orca\" and certificate leaf[subject.OU] = \"6CX3WHS9HZ\""

    public enum RawInventoryResult: Equatable, Sendable {
        case data(Data)
        case unavailable(AutomationInventoryAvailability)
    }

    public typealias InventoryProvider = @Sendable () async -> RawInventoryResult

    private let inventoryProvider: InventoryProvider?
    private let now: @Sendable () -> Date

    /// Public initializer never accepts an external executable path.
    /// Default provider runs the hardcoded `orcaExecutablePath` with fixed arguments,
    /// ancestor/leaf trust checks, `Orca.app` `SecStaticCode` signature validation,
    /// 3-second timeout, 1 MiB stdout cap, in-place JSON redaction, and `memset_s` wiping.
    public init(
        inventoryProvider: InventoryProvider? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.inventoryProvider = inventoryProvider
        self.now = now
    }

    public func audit() async -> AutomationPrecheckReport {
        if Task.isCancelled {
            return AutomationPrecheckReport(
                capturedAt: now(),
                availability: .commandFailed,
                findings: []
            )
        }

        if let inventoryProvider {
            let rawResult = await inventoryProvider()
            switch rawResult {
            case .unavailable(let reason):
                return AutomationPrecheckReport(
                    capturedAt: now(),
                    availability: reason,
                    findings: []
                )

            case .data(let data):
                guard data.count <= Self.maximumStdoutBytes else {
                    return AutomationPrecheckReport(
                        capturedAt: now(),
                        availability: .malformedOutput,
                        findings: []
                    )
                }
                guard let wires = Self.redactAndDecodeAutomations(fromCopyOf: data) else {
                    return AutomationPrecheckReport(
                        capturedAt: now(),
                        availability: .malformedOutput,
                        findings: []
                    )
                }

                let findings = wires
                    .map(Self.evaluateAutomation)
                    .sorted { $0.id < $1.id }

                return AutomationPrecheckReport(
                    capturedAt: now(),
                    availability: .available,
                    findings: findings
                )
            }
        }

        let outcome = await Self.fetchDecodedAutomationsFromFixedExecutable(
            executablePath: Self.orcaExecutablePath,
            arguments: Self.orcaArguments,
            timeout: Self.defaultTimeout,
            maximumStdoutBytes: Self.maximumStdoutBytes,
            requireOrcaBundleSignature: true
        )

        switch outcome {
        case .unavailable(let reason):
            return AutomationPrecheckReport(
                capturedAt: now(),
                availability: reason,
                findings: []
            )

        case .succeeded(let wires):
            let findings = wires
                .map(Self.evaluateAutomation)
                .sorted { $0.id < $1.id }

            return AutomationPrecheckReport(
                capturedAt: now(),
                availability: .available,
                findings: findings
            )
        }
    }

    // MARK: - Executable Trust & Signature Verification

    private struct VerifiedExecutableHandle {
        let leafFD: Int32
        let dev: dev_t
        let ino: ino_t
        let path: String
    }

    private enum ExecutableOpenOutcome {
        case success(VerifiedExecutableHandle)
        case failure(AutomationInventoryAvailability)
    }

    private enum SubprocessConsumeOutcome<T: Sendable>: Sendable {
        case success(T)
        case failure(AutomationInventoryAvailability)
    }

    /// Verifies every path component from `/` down to the leaf executable using
    /// `openat(..., O_NOFOLLOW)` + `fstat`, enforcing ownership, write-bit restrictions,
    /// executable permission, `F_GETPATH` path identity, and optional `Orca.app`
    /// `SecStaticCode` strict signature + sealed-resource validation.
    ///
    /// Returns `nil` when trusted, or the failure `AutomationInventoryAvailability` otherwise.
    internal static func checkExecutableTrust(
        atPath path: String,
        requireOrcaBundleSignature: Bool = false,
        currentUID: uid_t = Darwin.getuid(),
        effectiveUID: uid_t = Darwin.geteuid()
    ) -> AutomationInventoryAvailability? {
        switch openAndVerifyTrustedExecutable(
            atPath: path,
            requireOrcaBundleSignature: requireOrcaBundleSignature,
            currentUID: currentUID,
            effectiveUID: effectiveUID
        ) {
        case .success(let handle):
            Darwin.close(handle.leafFD)
            return nil
        case .failure(let reason):
            return reason
        }
    }

    private static func openAndVerifyTrustedExecutable(
        atPath path: String,
        requireOrcaBundleSignature: Bool,
        currentUID: uid_t = Darwin.getuid(),
        effectiveUID: uid_t = Darwin.geteuid()
    ) -> ExecutableOpenOutcome {
        guard path.hasPrefix("/"),
              path.count > 1,
              !path.hasSuffix("/"),
              !path.utf8.contains(0) else {
            return .failure(.untrustedExecutable)
        }

        let rawComponents = path.dropFirst().split(separator: "/", omittingEmptySubsequences: false)
        guard !rawComponents.isEmpty else {
            return .failure(.untrustedExecutable)
        }

        var components: [String] = []
        components.reserveCapacity(rawComponents.count)
        for segment in rawComponents {
            let name = String(segment)
            if name.isEmpty || name == "." || name == ".." {
                return .failure(.untrustedExecutable)
            }
            components.append(name)
        }

        var currentFD = Darwin.open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard currentFD >= 0 else {
            return .failure(.untrustedExecutable)
        }
        defer {
            if currentFD >= 0 {
                Darwin.close(currentFD)
            }
        }

        var rootStat = stat()
        guard Darwin.fstat(currentFD, &rootStat) == 0,
              (rootStat.st_mode & S_IFMT) == S_IFDIR,
              isAllowedOwner(rootStat.st_uid, currentUID: currentUID, effectiveUID: effectiveUID),
              (rootStat.st_mode & 0o002) == 0 else {
            return .failure(.untrustedExecutable)
        }

        var insideAppBundle = false
        var appBundlePath: String?
        var builtPath = ""

        // Step through every ancestor directory with `O_NOFOLLOW | O_DIRECTORY`.
        if components.count > 1 {
            for idx in 0..<(components.count - 1) {
                let comp = components[idx]
                let isDirectParentOfLeaf = (idx == components.count - 2)
                builtPath += "/\(comp)"
                if !insideAppBundle && comp.lowercased().hasSuffix(".app") {
                    insideAppBundle = true
                    appBundlePath = builtPath
                }

                let nextFD = comp.withCString { cName in
                    Darwin.openat(currentFD, cName, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC)
                }
                if nextFD < 0 {
                    let err = errno
                    if err == ELOOP {
                        return .failure(.untrustedExecutable)
                    }
                    if err == ENOENT {
                        return .failure(.orcaNotInstalled)
                    }
                    if err == ENOTDIR {
                        var probeStat = stat()
                        let stRes = comp.withCString { cName in
                            Darwin.fstatat(currentFD, cName, &probeStat, AT_SYMLINK_NOFOLLOW)
                        }
                        if stRes == 0 && (probeStat.st_mode & S_IFMT) == S_IFLNK {
                            return .failure(.untrustedExecutable)
                        }
                        if stRes != 0 && errno == ENOENT {
                            return .failure(.orcaNotInstalled)
                        }
                        return .failure(.untrustedExecutable)
                    }
                    return .failure(.untrustedExecutable)
                }

                var dirStat = stat()
                guard Darwin.fstat(nextFD, &dirStat) == 0,
                      (dirStat.st_mode & S_IFMT) == S_IFDIR else {
                    Darwin.close(nextFD)
                    return .failure(.untrustedExecutable)
                }

                guard isAllowedOwner(dirStat.st_uid, currentUID: currentUID, effectiveUID: effectiveUID) else {
                    Darwin.close(nextFD)
                    return .failure(.untrustedExecutable)
                }

                // Never permit world-writable ancestors (`0o002`).
                guard (dirStat.st_mode & 0o002) == 0 else {
                    Darwin.close(nextFD)
                    return .failure(.untrustedExecutable)
                }

                // Inside `.app` bundle, for any non-root ancestor, or for the direct parent of leaf:
                // strictly reject group/other write (`0o022`).
                // Outside `.app` bundle on `uid == 0` system parents (e.g. `/Applications` 0775),
                // allow `0o020` while still forbidding `0o002`.
                let strictNoGroupWrite = insideAppBundle || isDirectParentOfLeaf || (dirStat.st_uid != 0)
                if strictNoGroupWrite && (dirStat.st_mode & 0o022) != 0 {
                    Darwin.close(nextFD)
                    return .failure(.untrustedExecutable)
                }

                Darwin.close(currentFD)
                currentFD = nextFD
            }
        }

        // Open the leaf executable with `O_NOFOLLOW | O_NONBLOCK` while anchored on its verified parent directory FD.
        let leafName = components[components.count - 1]
        let leafFD = leafName.withCString { cName in
            Darwin.openat(currentFD, cName, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        }
        if leafFD < 0 {
            let err = errno
            if err == ELOOP {
                return .failure(.untrustedExecutable)
            }
            if err == ENOENT || err == ENOTDIR {
                return .failure(.orcaNotInstalled)
            }
            return .failure(.untrustedExecutable)
        }

        var leafStat = stat()
        guard Darwin.fstat(leafFD, &leafStat) == 0,
              (leafStat.st_mode & S_IFMT) == S_IFREG else {
            Darwin.close(leafFD)
            return .failure(.untrustedExecutable)
        }

        guard isAllowedOwner(leafStat.st_uid, currentUID: currentUID, effectiveUID: effectiveUID) else {
            Darwin.close(leafFD)
            return .failure(.untrustedExecutable)
        }

        guard (leafStat.st_mode & 0o022) == 0 else {
            Darwin.close(leafFD)
            return .failure(.untrustedExecutable)
        }

        let hasAnyExecBit = (leafStat.st_mode & (S_IXUSR | S_IXGRP | S_IXOTH)) != 0
        guard hasAnyExecBit else {
            Darwin.close(leafFD)
            return .failure(.untrustedExecutable)
        }

        guard let fixedPath = resolvedPathFromFileDescriptor(leafFD),
              fixedPath == path else {
            Darwin.close(leafFD)
            return .failure(.untrustedExecutable)
        }

        guard path.withCString({ Darwin.access($0, X_OK) }) == 0 else {
            Darwin.close(leafFD)
            return .failure(.untrustedExecutable)
        }

        if requireOrcaBundleSignature {
            guard let bundlePath = appBundlePath,
                  path.hasPrefix(bundlePath + "/Contents/"),
                  verifyOrcaBundleSignature(atBundlePath: bundlePath) else {
                Darwin.close(leafFD)
                return .failure(.untrustedExecutable)
            }
        }

        // Close parent directory FD; caller owns `leafFD` to pin the file across `posix_spawn`.
        return .success(
            VerifiedExecutableHandle(
                leafFD: leafFD,
                dev: leafStat.st_dev,
                ino: leafStat.st_ino,
                path: path
            )
        )
    }

    private static func isAllowedOwner(_ uid: uid_t, currentUID: uid_t, effectiveUID: uid_t) -> Bool {
        uid == 0 || uid == currentUID || uid == effectiveUID
    }

    private static func resolvedPathFromFileDescriptor(_ fd: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) + 1)
        let rc = buffer.withUnsafeMutableBufferPointer { ptr -> Int32 in
            guard let base = ptr.baseAddress else { return -1 }
            return Darwin.fcntl(fd, F_GETPATH, base)
        }
        guard rc == 0 else {
            return nil
        }
        buffer[buffer.count - 1] = 0
        return String(cString: buffer)
    }

    internal static func verifyOrcaBundleSignature(atBundlePath bundlePath: String) -> Bool {
        let bundleURL = URL(fileURLWithPath: bundlePath) as CFURL
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(bundleURL, SecCSFlags(rawValue: 0), &staticCode) == errSecSuccess,
              let staticCode else {
            return false
        }

        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(
            orcaBundleRequirementString as CFString,
            SecCSFlags(rawValue: 0),
            &requirement
        ) == errSecSuccess, let requirement else {
            return false
        }

        // Strict validation WITHOUT `kSecCSDoNotValidateResources`, ensuring
        // `Contents/Resources/bin/orca` is verified as a Sealed Resource.
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(staticCode, flags, requirement) == errSecSuccess
    }

    // MARK: - Self-Contained Bounded Subprocess with Zero-Wiped Buffers

    private struct ChildProcessIdentity: Equatable, Sendable {
        let pid: pid_t
        let startSeconds: UInt64
        let startMicroseconds: UInt64
        let parentPID: pid_t
    }

    private struct SubprocessControlState: Sendable {
        var pid: pid_t?
        var identity: ChildProcessIdentity?
        var reaped = false
        var exitStatus: Int32 = 0
        var timedOut = false
        var cancelled = false
        var exceededOutputLimit = false
        var toctouMismatch = false
        var terminationRequested = false
    }

    private enum DecodedSubprocessOutcome: Sendable {
        case succeeded([OrcaAutomationWire])
        case unavailable(AutomationInventoryAvailability)
    }

    private enum ManagedReadOutcome {
        case ok(byteCount: Int)
        case exceededLimit
        case readError
    }

    /// Manually managed raw buffer whose old allocations are always wiped with
    /// `Darwin.memset_s` before deallocation, and whose active allocation is wiped on `wipeAndDeallocate()`.
    private struct SecureByteAccumulator {
        private(set) var pointer: UnsafeMutableRawPointer?
        private(set) var capacity: Int = 0
        private(set) var count: Int = 0

        mutating func append(
            from source: UnsafeRawPointer,
            byteCount: Int,
            maximumBytes: Int
        ) -> Bool {
            guard byteCount >= 0 else { return false }
            let (newCount, overflow) = count.addingReportingOverflow(byteCount)
            guard !overflow, newCount <= maximumBytes else {
                return false
            }
            if byteCount == 0 {
                return true
            }
            if newCount > capacity {
                let targetCapacity = max(
                    min(maximumBytes, max(4_096, capacity * 2)),
                    newCount
                )
                guard grow(to: targetCapacity) else {
                    return false
                }
            }
            guard let dst = pointer else { return false }
            (dst + count).copyMemory(from: source, byteCount: byteCount)
            count = newCount
            return true
        }

        private mutating func grow(to newCapacity: Int) -> Bool {
            guard newCapacity > capacity else { return true }
            let newPointer = UnsafeMutableRawPointer.allocate(byteCount: newCapacity, alignment: 1)
            if let oldPointer = pointer {
                if count > 0 {
                    newPointer.copyMemory(from: oldPointer, byteCount: count)
                }
                _ = Darwin.memset_s(oldPointer, capacity, 0, capacity)
                oldPointer.deallocate()
            }
            pointer = newPointer
            capacity = newCapacity
            return true
        }

        mutating func wipeAndDeallocate() {
            if let ptr = pointer {
                if capacity > 0 {
                    _ = Darwin.memset_s(ptr, capacity, 0, capacity)
                }
                ptr.deallocate()
            }
            pointer = nil
            capacity = 0
            count = 0
        }
    }

    /// Reads at most `maximumBytes` bytes from `readFD` into `accumulator` using a manually
    /// allocated 16 KiB chunk buffer wiped via `Darwin.memset_s` on every exit path.
    private static func readBoundedIntoSecureAccumulator(
        fromFileDescriptor readFD: Int32,
        maximumBytes: Int,
        accumulator: inout SecureByteAccumulator
    ) -> ManagedReadOutcome {
        let chunk = UnsafeMutableRawBufferPointer.allocate(byteCount: readChunkBytes, alignment: 1)
        defer {
            if let base = chunk.baseAddress {
                _ = Darwin.memset_s(base, chunk.count, 0, chunk.count)
            }
            chunk.deallocate()
        }

        guard let chunkBase = chunk.baseAddress else {
            return .readError
        }

        while true {
            let bytesRead = Darwin.read(readFD, chunkBase, chunk.count)
            if bytesRead > 0 {
                let n = Int(bytesRead)
                guard accumulator.append(from: chunkBase, byteCount: n, maximumBytes: maximumBytes) else {
                    return .exceededLimit
                }
            } else if bytesRead == 0 {
                return .ok(byteCount: accumulator.count)
            } else {
                if errno == EINTR {
                    continue
                }
                return .readError
            }
        }
    }

    private static func childProcessIdentity(of pid: pid_t) -> ChildProcessIdentity? {
        guard pid > 0 else { return nil }
        var info = proc_bsdinfo()
        let expectedSize = Int32(MemoryLayout<proc_bsdinfo>.size)
        let copied = withUnsafeMutablePointer(to: &info) { pointer in
            proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, pointer, expectedSize)
        }
        guard copied == expectedSize, info.pbi_pid == UInt32(pid) else {
            return nil
        }
        return ChildProcessIdentity(
            pid: pid,
            startSeconds: info.pbi_start_tvsec,
            startMicroseconds: info.pbi_start_tvusec,
            parentPID: pid_t(info.pbi_ppid)
        )
    }

    private static func reapIfExitedLocked(_ state: inout SubprocessControlState) -> Bool {
        if state.reaped {
            return true
        }
        guard let pid = state.pid, pid > 0 else {
            return true
        }
        while true {
            var status: Int32 = 0
            let result = Darwin.waitpid(pid, &status, WNOHANG)
            if result == pid {
                state.reaped = true
                state.exitStatus = status
                return true
            }
            if result == 0 {
                return false
            }
            if errno == EINTR {
                continue
            }
            if errno == ECHILD {
                state.reaped = true
                return true
            }
            return false
        }
    }

    private static func sendSignalLocked(
        _ signalNumber: Int32,
        state: inout SubprocessControlState
    ) -> Bool {
        if reapIfExitedLocked(&state) {
            return false
        }
        guard let pid = state.pid,
              pid > 0,
              let expectedIdentity = state.identity,
              let currentIdentity = childProcessIdentity(of: pid),
              currentIdentity == expectedIdentity,
              currentIdentity.parentPID == Darwin.getpid() else {
            return false
        }
        _ = Darwin.kill(-pid, signalNumber)
        _ = Darwin.kill(pid, signalNumber)
        return true
    }

    private static func terminateProcessSafely(
        stateLock: OSAllocatedUnfairLock<SubprocessControlState>,
        immediateKill: Bool = false
    ) {
        let shouldScheduleEscalation: Bool = stateLock.withLock { state in
            guard !state.reaped, state.pid != nil else {
                return false
            }
            if immediateKill {
                state.terminationRequested = true
                _ = sendSignalLocked(SIGKILL, state: &state)
                return false
            }
            let isFirstRequest = !state.terminationRequested
            state.terminationRequested = true
            _ = sendSignalLocked(SIGTERM, state: &state)
            return isFirstRequest && !state.reaped
        }

        guard shouldScheduleEscalation else { return }

        Task.detached(priority: .utility) {
            try? await Task.sleep(for: .milliseconds(100))
            stateLock.withLock { state in
                _ = sendSignalLocked(SIGKILL, state: &state)
            }
        }
    }

    private static func waitForChildReap(
        stateLock: OSAllocatedUnfairLock<SubprocessControlState>
    ) {
        var pollMicroseconds: useconds_t = 1_000
        while true {
            let reaped = stateLock.withLock { state in
                reapIfExitedLocked(&state)
            }
            if reaped {
                return
            }
            Darwin.usleep(pollMicroseconds)
            if pollMicroseconds < 10_000 {
                pollMicroseconds = min(10_000, pollMicroseconds * 2)
            }
        }
    }

    /// Runs a verified fixed executable, pins its `leafFD` across `posix_spawn` with post-spawn
    /// `lstat` `(st_dev, st_ino)` verification, reads bounded stdout into a zero-wiped manual
    /// buffer, redacts sensitive JSON fields in place, and invokes `consumeRedactedBuffer`
    /// BEFORE `memset_s` zeroes and frees the buffer.
    private static func runTrustedSubprocessAndConsume<T: Sendable>(
        executablePath: String,
        arguments: [String],
        timeout: TimeInterval,
        maximumStdoutBytes: Int,
        requireOrcaBundleSignature: Bool,
        consumeRedactedBuffer: @escaping @Sendable (UnsafeMutableBufferPointer<UInt8>) -> T?
    ) async -> SubprocessConsumeOutcome<T> {
        if Task.isCancelled {
            return .failure(.commandFailed)
        }
        guard timeout > 0 else {
            return .failure(.commandFailed)
        }
        guard maximumStdoutBytes >= 0 else {
            return .failure(.malformedOutput)
        }

        let stateLock = OSAllocatedUnfairLock(initialState: SubprocessControlState())

        let worker = Task.detached(priority: .utility) { () -> SubprocessConsumeOutcome<T> in
            let abortedBeforeTrust: Bool = stateLock.withLock { $0.cancelled || $0.timedOut }
            if abortedBeforeTrust {
                return .failure(.commandFailed)
            }

            let verifiedHandle: VerifiedExecutableHandle
            switch openAndVerifyTrustedExecutable(
                atPath: executablePath,
                requireOrcaBundleSignature: requireOrcaBundleSignature
            ) {
            case .success(let handle):
                verifiedHandle = handle
            case .failure(let trustFailure):
                return .failure(trustFailure)
            }
            var leafFD = verifiedHandle.leafFD
            defer {
                if leafFD >= 0 {
                    Darwin.close(leafFD)
                }
            }

            var pipeFDs: [Int32] = [-1, -1]
            guard Darwin.pipe(&pipeFDs) == 0 else {
                return .failure(.commandFailed)
            }
            let readFD = pipeFDs[0]
            let writeFD = pipeFDs[1]
            _ = Darwin.fcntl(readFD, F_SETFD, FD_CLOEXEC)
            _ = Darwin.fcntl(writeFD, F_SETFD, FD_CLOEXEC)

            var fileActions: posix_spawn_file_actions_t?
            guard Darwin.posix_spawn_file_actions_init(&fileActions) == 0 else {
                Darwin.close(readFD)
                Darwin.close(writeFD)
                return .failure(.commandFailed)
            }
            defer { Darwin.posix_spawn_file_actions_destroy(&fileActions) }

            let actionsConfigured =
                Darwin.posix_spawn_file_actions_addopen(&fileActions, STDIN_FILENO, "/dev/null", O_RDONLY, 0) == 0
                && Darwin.posix_spawn_file_actions_adddup2(&fileActions, writeFD, STDOUT_FILENO) == 0
                && Darwin.posix_spawn_file_actions_addopen(&fileActions, STDERR_FILENO, "/dev/null", O_WRONLY, 0) == 0
                && Darwin.posix_spawn_file_actions_addclose(&fileActions, readFD) == 0
                && (writeFD == STDOUT_FILENO || Darwin.posix_spawn_file_actions_addclose(&fileActions, writeFD) == 0)

            guard actionsConfigured else {
                Darwin.close(readFD)
                Darwin.close(writeFD)
                return .failure(.commandFailed)
            }

            var spawnAttr: posix_spawnattr_t?
            guard Darwin.posix_spawnattr_init(&spawnAttr) == 0 else {
                Darwin.close(readFD)
                Darwin.close(writeFD)
                return .failure(.commandFailed)
            }
            defer { Darwin.posix_spawnattr_destroy(&spawnAttr) }

            let spawnFlags = Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETPGROUP)
            guard Darwin.posix_spawnattr_setflags(&spawnAttr, spawnFlags) == 0,
                  Darwin.posix_spawnattr_setpgroup(&spawnAttr, 0) == 0 else {
                Darwin.close(readFD)
                Darwin.close(writeFD)
                return .failure(.commandFailed)
            }

            let argvStrings = [verifiedHandle.path] + arguments
            var cArgv: [UnsafeMutablePointer<CChar>?] = argvStrings.map { strdup($0) }
            defer {
                for ptr in cArgv {
                    if let ptr { free(ptr) }
                }
            }
            guard !cArgv.contains(where: { $0 == nil }) else {
                Darwin.close(readFD)
                Darwin.close(writeFD)
                return .failure(.commandFailed)
            }
            cArgv.append(nil)

            let envStrings = [
                "PATH=/usr/bin:/bin:/usr/sbin:/sbin",
                "LC_ALL=C"
            ]
            var cEnvp: [UnsafeMutablePointer<CChar>?] = envStrings.map { strdup($0) }
            defer {
                for ptr in cEnvp {
                    if let ptr { free(ptr) }
                }
            }
            guard !cEnvp.contains(where: { $0 == nil }) else {
                Darwin.close(readFD)
                Darwin.close(writeFD)
                return .failure(.commandFailed)
            }
            cEnvp.append(nil)

            let abortedRightBeforeSpawn: Bool = stateLock.withLock { $0.cancelled || $0.timedOut }
            if abortedRightBeforeSpawn {
                Darwin.close(readFD)
                Darwin.close(writeFD)
                return .failure(.commandFailed)
            }

            var spawnedPID: pid_t = 0
            let spawnResult: Int32 = verifiedHandle.path.withCString { cPath in
                cArgv.withUnsafeMutableBufferPointer { argvBuf in
                    cEnvp.withUnsafeMutableBufferPointer { envpBuf in
                        Darwin.posix_spawn(
                            &spawnedPID,
                            cPath,
                            &fileActions,
                            &spawnAttr,
                            argvBuf.baseAddress,
                            envpBuf.baseAddress
                        )
                    }
                }
            }

            // Close parent's write end immediately so EOF is observed as soon as child exits.
            Darwin.close(writeFD)

            guard spawnResult == 0, spawnedPID > 0 else {
                Darwin.close(readFD)
                return .failure(.commandFailed)
            }

            let childPID = spawnedPID
            let spawnedIdentity = childProcessIdentity(of: childPID)

            // Post-spawn TOCTOU check BEFORE releasing pinned `leafFD`:
            // verify the path still resolves to the exact same `(st_dev, st_ino)` regular file.
            var postStat = stat()
            let postLstatOK = verifiedHandle.path.withCString { Darwin.lstat($0, &postStat) } == 0
                && (postStat.st_mode & S_IFMT) == S_IFREG
                && postStat.st_dev == verifiedHandle.dev
                && postStat.st_ino == verifiedHandle.ino

            // Release pinned `leafFD` immediately after post-spawn verification.
            Darwin.close(leafFD)
            leafFD = -1

            let shouldImmediateKill: Bool
            let shouldGracefulTerminate: Bool
            (shouldImmediateKill, shouldGracefulTerminate) = stateLock.withLock { state in
                state.pid = childPID
                state.identity = spawnedIdentity
                if !postLstatOK {
                    state.toctouMismatch = true
                    return (true, false)
                }
                return (false, state.timedOut || state.cancelled)
            }

            if shouldImmediateKill {
                terminateProcessSafely(stateLock: stateLock, immediateKill: true)
                Darwin.close(readFD)
                waitForChildReap(stateLock: stateLock)
                return .failure(.untrustedExecutable)
            }
            if shouldGracefulTerminate {
                terminateProcessSafely(stateLock: stateLock)
            }

            var accumulator = SecureByteAccumulator()
            defer {
                accumulator.wipeAndDeallocate()
            }

            let readOutcome = readBoundedIntoSecureAccumulator(
                fromFileDescriptor: readFD,
                maximumBytes: maximumStdoutBytes,
                accumulator: &accumulator
            )
            Darwin.close(readFD)

            switch readOutcome {
            case .ok:
                break
            case .exceededLimit:
                stateLock.withLock { state in
                    state.exceededOutputLimit = true
                }
                terminateProcessSafely(stateLock: stateLock)
            case .readError:
                terminateProcessSafely(stateLock: stateLock)
            }

            waitForChildReap(stateLock: stateLock)

            let finalState = stateLock.withLock { $0 }
            if finalState.toctouMismatch {
                return .failure(.untrustedExecutable)
            }
            if finalState.cancelled || finalState.timedOut {
                return .failure(.commandFailed)
            }
            if finalState.exceededOutputLimit {
                return .failure(.malformedOutput)
            }

            guard case .ok(let byteCount) = readOutcome else {
                return .failure(.commandFailed)
            }

            let waitStatus = finalState.exitStatus
            let terminationSignal = waitStatus & 0x7f
            guard terminationSignal == 0 else {
                return .failure(.commandFailed)
            }
            let exitCode = (waitStatus >> 8) & 0xff
            guard exitCode == 0 else {
                return .failure(.commandFailed)
            }

            guard byteCount > 0, let rawBase = accumulator.pointer else {
                return .failure(.malformedOutput)
            }

            let byteBuffer = UnsafeMutableBufferPointer(
                start: rawBase.assumingMemoryBound(to: UInt8.self),
                count: byteCount
            )
            guard redactSensitiveJSONBytesInPlace(byteBuffer) else {
                return .failure(.malformedOutput)
            }

            guard let result = consumeRedactedBuffer(byteBuffer) else {
                return .failure(.malformedOutput)
            }
            return .success(result)
        }

        let timeoutTask = Task.detached(priority: .utility) {
            do {
                try await Task.sleep(for: .seconds(timeout))
            } catch {
                return
            }
            let shouldKill: Bool = stateLock.withLock { state in
                guard !state.reaped else { return false }
                state.timedOut = true
                return state.pid != nil
            }
            if shouldKill {
                terminateProcessSafely(stateLock: stateLock)
            }
        }
        defer { timeoutTask.cancel() }

        return await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            timeoutTask.cancel()
            let shouldKill: Bool = stateLock.withLock { state in
                guard !state.reaped else { return false }
                state.cancelled = true
                return state.pid != nil
            }
            if shouldKill {
                terminateProcessSafely(stateLock: stateLock)
            }
        }
    }

    private static func fetchDecodedAutomationsFromFixedExecutable(
        executablePath: String,
        arguments: [String],
        timeout: TimeInterval,
        maximumStdoutBytes: Int,
        requireOrcaBundleSignature: Bool
    ) async -> DecodedSubprocessOutcome {
        let result = await runTrustedSubprocessAndConsume(
            executablePath: executablePath,
            arguments: arguments,
            timeout: timeout,
            maximumStdoutBytes: maximumStdoutBytes,
            requireOrcaBundleSignature: requireOrcaBundleSignature
        ) { redactedBuffer in
            decodeAutomationsSinglePass(fromRedactedBuffer: redactedBuffer)
        }

        switch result {
        case .success(let wires):
            return .succeeded(wires)
        case .failure(let reason):
            return .unavailable(reason)
        }
    }

    /// Internal test hook exercising the exact self-contained bounded subprocess,
    /// ancestor/leaf trust checks, TOCTOU check, zero-wiped buffers, and in-place redaction.
    internal static func fetchInventoryFromFixedExecutable(
        executablePath: String,
        arguments: [String],
        timeout: TimeInterval,
        maximumStdoutBytes: Int,
        requireOrcaBundleSignature: Bool = false
    ) async -> RawInventoryResult {
        let result = await runTrustedSubprocessAndConsume(
            executablePath: executablePath,
            arguments: arguments,
            timeout: timeout,
            maximumStdoutBytes: maximumStdoutBytes,
            requireOrcaBundleSignature: requireOrcaBundleSignature
        ) { redactedBuffer -> Data? in
            guard let base = redactedBuffer.baseAddress else { return Data() }
            return Data(bytes: base, count: redactedBuffer.count)
        }

        switch result {
        case .success(let redactedData):
            return .data(redactedData)
        case .failure(let reason):
            return .unavailable(reason)
        }
    }

    // MARK: - Byte-Level In-Place RFC 8259 Redaction (Zero Prompt / Command Materialization)

    /// Performs a single-pass RFC 8259 UTF-8 lexical scan over `buffer` and overwrites sensitive
    /// values in place without changing buffer length:
    /// - `"prompt": "..."` -> `""` + `0x20` padding; nested `{...}` / `[...]` -> `null` + `0x20` padding.
    /// - `"precheck": "..."` or `"precheck": { "command": "..." }` -> `"1"` + `0x20` if decoded
    ///   content contains any non-whitespace character, or `""` + `0x20` if empty/whitespace-only.
    /// Returns `false` if the buffer is not syntactically valid JSON (fail-closed).
    internal static func redactSensitiveJSONBytesInPlace(
        _ buffer: UnsafeMutableBufferPointer<UInt8>
    ) -> Bool {
        var scanner = JSONByteRedactor(buffer: buffer)
        return scanner.redactRoot()
    }

    private struct JSONByteRedactor {
        let buffer: UnsafeMutableBufferPointer<UInt8>
        var index: Int = 0

        init(buffer: UnsafeMutableBufferPointer<UInt8>) {
            self.buffer = buffer
            // Skip optional UTF-8 BOM if present so Foundation JSONDecoder also stays aligned.
            if buffer.count >= 3, buffer[0] == 0xEF, buffer[1] == 0xBB, buffer[2] == 0xBF {
                self.index = 3
            }
        }

        mutating func redactRoot() -> Bool {
            skipWhitespace()
            guard index < buffer.count else { return false }
            guard scanValue(depth: 0, redactAction: .none, insidePrecheckObject: false) else {
                return false
            }
            skipWhitespace()
            return index == buffer.count
        }

        private enum RedactAction {
            case none
            case wipePrompt
            case classifyPrecheckCommand
            case enterPrecheckValue
        }

        private mutating func skipWhitespace() {
            while index < buffer.count {
                let b = buffer[index]
                if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D {
                    index += 1
                } else {
                    break
                }
            }
        }

        private mutating func scanValue(
            depth: Int,
            redactAction: RedactAction,
            insidePrecheckObject: Bool
        ) -> Bool {
            guard depth <= AutomationPrecheckAdvisor.maximumJSONNestingDepth else {
                return false
            }
            skipWhitespace()
            guard index < buffer.count else { return false }

            let b = buffer[index]
            switch b {
            case 0x7B: // '{'
                let valStart = index
                let childInsidePrecheck = insidePrecheckObject || (redactAction == .enterPrecheckValue)
                guard scanObject(depth: depth + 1, insidePrecheckObject: childInsidePrecheck) else {
                    return false
                }
                let valEnd = index
                if redactAction == .wipePrompt {
                    overwriteNestedContainer(start: valStart, end: valEnd, isObject: true)
                }
                return true

            case 0x5B: // '['
                let valStart = index
                guard scanArray(depth: depth + 1) else {
                    return false
                }
                let valEnd = index
                if redactAction == .wipePrompt {
                    overwriteNestedContainer(start: valStart, end: valEnd, isObject: false)
                }
                return true

            case 0x22: // '"'
                guard let (strStart, strEnd) = scanStringLiteral() else {
                    return false
                }
                switch redactAction {
                case .wipePrompt:
                    overwriteStringWithEmpty(start: strStart, end: strEnd)
                case .classifyPrecheckCommand, .enterPrecheckValue:
                    let hasNonWS = jsonStringContainsNonWhitespace(start: strStart, end: strEnd)
                    overwriteStringWithFlag(start: strStart, end: strEnd, nonEmpty: hasNonWS)
                case .none:
                    break
                }
                return true

            case 0x74: // 't' -> true
                return consumeLiteral([0x74, 0x72, 0x75, 0x65])

            case 0x66: // 'f' -> false
                return consumeLiteral([0x66, 0x61, 0x6C, 0x73, 0x65])

            case 0x6E: // 'n' -> null
                return consumeLiteral([0x6E, 0x75, 0x6C, 0x6C])

            case 0x2D, 0x30...0x39: // '-' or '0'...'9'
                return scanNumber()

            default:
                return false
            }
        }

        private mutating func scanObject(depth: Int, insidePrecheckObject: Bool) -> Bool {
            guard index < buffer.count, buffer[index] == 0x7B else { return false }
            index += 1
            skipWhitespace()
            if index < buffer.count && buffer[index] == 0x7D {
                index += 1
                return true
            }

            while true {
                skipWhitespace()
                guard let (keyStart, keyEnd) = scanStringLiteral() else {
                    return false
                }
                skipWhitespace()
                guard index < buffer.count, buffer[index] == 0x3A else { // ':'
                    return false
                }
                index += 1

                let action: RedactAction
                if jsonStringEqualsASCII(start: keyStart, end: keyEnd, expected: Self.promptKeyBytes) {
                    action = .wipePrompt
                } else if jsonStringEqualsASCII(start: keyStart, end: keyEnd, expected: Self.precheckKeyBytes) {
                    action = .enterPrecheckValue
                } else if insidePrecheckObject
                    && jsonStringEqualsASCII(start: keyStart, end: keyEnd, expected: Self.commandKeyBytes) {
                    action = .classifyPrecheckCommand
                } else {
                    action = .none
                }

                guard scanValue(
                    depth: depth,
                    redactAction: action,
                    insidePrecheckObject: false
                ) else {
                    return false
                }

                skipWhitespace()
                guard index < buffer.count else { return false }
                let sep = buffer[index]
                if sep == 0x2C { // ','
                    index += 1
                    continue
                }
                if sep == 0x7D { // '}'
                    index += 1
                    return true
                }
                return false
            }
        }

        private mutating func scanArray(depth: Int) -> Bool {
            guard index < buffer.count, buffer[index] == 0x5B else { return false }
            index += 1
            skipWhitespace()
            if index < buffer.count && buffer[index] == 0x5D {
                index += 1
                return true
            }

            while true {
                guard scanValue(depth: depth, redactAction: .none, insidePrecheckObject: false) else {
                    return false
                }
                skipWhitespace()
                guard index < buffer.count else { return false }
                let sep = buffer[index]
                if sep == 0x2C { // ','
                    index += 1
                    continue
                }
                if sep == 0x5D { // ']'
                    index += 1
                    return true
                }
                return false
            }
        }

        /// Scans a JSON string literal starting at `index` (pointing at opening `"`).
        /// Returns `(startQuoteIndex, exclusiveEndAfterClosingQuote)`.
        private mutating func scanStringLiteral() -> (Int, Int)? {
            guard index < buffer.count, buffer[index] == 0x22 else { return nil }
            let start = index
            index += 1
            while index < buffer.count {
                let b = buffer[index]
                if b == 0x22 { // closing '"'
                    index += 1
                    return (start, index)
                }
                if b == 0x5C { // '\'
                    index += 1
                    guard index < buffer.count else { return nil }
                    let esc = buffer[index]
                    if esc == 0x75 { // 'u' -> 4 hex digits
                        index += 1
                        guard index + 4 <= buffer.count else { return nil }
                        for offset in 0..<4 {
                            guard Self.hexDigitValue(buffer[index + offset]) != nil else {
                                return nil
                            }
                        }
                        index += 4
                        continue
                    }
                    // Valid JSON single-char escapes: ", \, /, b, f, n, r, t
                    guard esc == 0x22 || esc == 0x5C || esc == 0x2F
                        || esc == 0x62 || esc == 0x66 || esc == 0x6E
                        || esc == 0x72 || esc == 0x74 else {
                        return nil
                    }
                    index += 1
                    continue
                }
                if b < 0x20 {
                    // Unescaped control character is illegal in RFC 8259 JSON strings.
                    return nil
                }
                index += 1
            }
            return nil
        }

        private mutating func consumeLiteral(_ expected: [UInt8]) -> Bool {
            guard index + expected.count <= buffer.count else { return false }
            for i in 0..<expected.count {
                if buffer[index + i] != expected[i] {
                    return false
                }
            }
            index += expected.count
            return true
        }

        private mutating func scanNumber() -> Bool {
            if index < buffer.count, buffer[index] == 0x2D { // '-'
                index += 1
            }
            guard index < buffer.count else { return false }
            if buffer[index] == 0x30 { // '0'
                index += 1
            } else if buffer[index] >= 0x31 && buffer[index] <= 0x39 {
                while index < buffer.count, buffer[index] >= 0x30 && buffer[index] <= 0x39 {
                    index += 1
                }
            } else {
                return false
            }

            if index < buffer.count, buffer[index] == 0x2E { // '.'
                index += 1
                let fracStart = index
                while index < buffer.count, buffer[index] >= 0x30 && buffer[index] <= 0x39 {
                    index += 1
                }
                guard index > fracStart else { return false }
            }

            if index < buffer.count, buffer[index] == 0x65 || buffer[index] == 0x45 { // 'e' / 'E'
                index += 1
                if index < buffer.count, buffer[index] == 0x2B || buffer[index] == 0x2D {
                    index += 1
                }
                let expStart = index
                while index < buffer.count, buffer[index] >= 0x30 && buffer[index] <= 0x39 {
                    index += 1
                }
                guard index > expStart else { return false }
            }
            return true
        }

        private static let promptKeyBytes: [UInt8] = Array("prompt".utf8)
        private static let precheckKeyBytes: [UInt8] = Array("precheck".utf8)
        private static let commandKeyBytes: [UInt8] = Array("command".utf8)

        /// Compares a JSON string literal (supporting `\uXXXX` and standard escapes) against an
        /// ASCII expected byte sequence without allocating any Swift `String`.
        private func jsonStringEqualsASCII(start: Int, end: Int, expected: [UInt8]) -> Bool {
            var pos = start + 1
            let contentEnd = end - 1
            var matchIdx = 0

            while pos < contentEnd {
                guard matchIdx < expected.count else { return false }
                let b = buffer[pos]
                if b == 0x5C { // '\'
                    pos += 1
                    guard pos < contentEnd else { return false }
                    let esc = buffer[pos]
                    let decoded: UInt32
                    switch esc {
                    case 0x22: decoded = 0x22; pos += 1
                    case 0x5C: decoded = 0x5C; pos += 1
                    case 0x2F: decoded = 0x2F; pos += 1
                    case 0x62: decoded = 0x08; pos += 1
                    case 0x66: decoded = 0x0C; pos += 1
                    case 0x6E: decoded = 0x0A; pos += 1
                    case 0x72: decoded = 0x0D; pos += 1
                    case 0x74: decoded = 0x09; pos += 1
                    case 0x75:
                        guard pos + 4 < contentEnd,
                              let u = decodeHex4(at: pos + 1) else {
                            return false
                        }
                        decoded = u
                        pos += 5
                    default:
                        return false
                    }
                    guard decoded == UInt32(expected[matchIdx]) else { return false }
                    matchIdx += 1
                } else {
                    guard b == expected[matchIdx] else { return false }
                    pos += 1
                    matchIdx += 1
                }
            }
            return matchIdx == expected.count
        }

        /// Determines on raw UTF-8 JSON string bytes (handling escapes including `\t`, `\r`, `\n`,
        /// `\u0020`, etc.) whether the decoded string contains at least one non-whitespace character.
        private func jsonStringContainsNonWhitespace(start: Int, end: Int) -> Bool {
            var pos = start + 1
            let contentEnd = end - 1

            while pos < contentEnd {
                let b = buffer[pos]
                if b == 0x5C {
                    pos += 1
                    guard pos < contentEnd else { return false }
                    let esc = buffer[pos]
                    switch esc {
                    case 0x74, 0x72, 0x6E: // \t, \r, \n
                        pos += 1
                        continue
                    case 0x75: // \uXXXX
                        guard pos + 4 < contentEnd,
                              let u = decodeHex4(at: pos + 1) else {
                            return false
                        }
                        pos += 5
                        if u == 0x20 || u == 0x09 || u == 0x0A || u == 0x0D {
                            continue
                        }
                        return true
                    default:
                        // Any other escape (\", \\, \/, \b, \f) is non-whitespace.
                        return true
                    }
                } else {
                    if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D {
                        pos += 1
                        continue
                    }
                    return true
                }
            }
            return false
        }

        private func decodeHex4(at offset: Int) -> UInt32? {
            guard offset + 4 <= buffer.count,
                  let h0 = Self.hexDigitValue(buffer[offset]),
                  let h1 = Self.hexDigitValue(buffer[offset + 1]),
                  let h2 = Self.hexDigitValue(buffer[offset + 2]),
                  let h3 = Self.hexDigitValue(buffer[offset + 3]) else {
                return nil
            }
            return (h0 << 12) | (h1 << 8) | (h2 << 4) | h3
        }

        private static func hexDigitValue(_ b: UInt8) -> UInt32? {
            if b >= 0x30 && b <= 0x39 { return UInt32(b - 0x30) }
            if b >= 0x41 && b <= 0x46 { return UInt32(b - 0x41 + 10) }
            if b >= 0x61 && b <= 0x66 { return UInt32(b - 0x61 + 10) }
            return nil
        }

        private func overwriteStringWithEmpty(start: Int, end: Int) {
            guard end - start >= 2 else { return }
            buffer[start] = 0x22
            buffer[start + 1] = 0x22
            for i in (start + 2)..<end {
                buffer[i] = 0x20
            }
        }

        private func overwriteStringWithFlag(start: Int, end: Int, nonEmpty: Bool) {
            if nonEmpty && (end - start) >= 3 {
                buffer[start] = 0x22
                buffer[start + 1] = 0x31 // '1'
                buffer[start + 2] = 0x22
                for i in (start + 3)..<end {
                    buffer[i] = 0x20
                }
            } else {
                overwriteStringWithEmpty(start: start, end: end)
            }
        }

        private func overwriteNestedContainer(start: Int, end: Int, isObject: Bool) {
            let length = end - start
            guard length >= 2 else { return }
            if length >= 4 {
                buffer[start] = 0x6E     // 'n'
                buffer[start + 1] = 0x75 // 'u'
                buffer[start + 2] = 0x6C // 'l'
                buffer[start + 3] = 0x6C // 'l'
                for i in (start + 4)..<end {
                    buffer[i] = 0x20
                }
            } else {
                buffer[start] = isObject ? 0x7B : 0x5B
                buffer[start + 1] = isObject ? 0x7D : 0x5D
                for i in (start + 2)..<end {
                    buffer[i] = 0x20
                }
            }
        }
    }

    // MARK: - Single-Pass Wire Decoding (Zero `prompt` / `precheck.command` Retention)

    private struct AnyDecodableDiscard: Decodable {
        init(from decoder: Decoder) throws {
            if var unkeyed = try? decoder.unkeyedContainer() {
                while !unkeyed.isAtEnd {
                    _ = try unkeyed.decode(AnyDecodableDiscard.self)
                }
            } else if let keyed = try? decoder.container(keyedBy: DynamicCodingKey.self) {
                for key in keyed.allKeys {
                    _ = try keyed.decode(AnyDecodableDiscard.self, forKey: key)
                }
            } else if let single = try? decoder.singleValueContainer() {
                if single.decodeNil() {
                    return
                }
                if (try? single.decode(Bool.self)) != nil { return }
                if (try? single.decode(Int64.self)) != nil { return }
                if (try? single.decode(Double.self)) != nil { return }
                if (try? single.decode(String.self)) != nil { return }
            }
        }
    }

    private struct DynamicCodingKey: CodingKey {
        var stringValue: String
        var intValue: Int?

        init?(stringValue: String) {
            self.stringValue = stringValue
            self.intValue = nil
        }

        init?(intValue: Int) {
            self.stringValue = "\(intValue)"
            self.intValue = intValue
        }
    }

    /// Decodes trigger presence only (`once`, `on`); never stores payload text.
    private struct TriggerPresenceOnly: Decodable {
        let isPresent: Bool

        init(from decoder: Decoder) throws {
            if let single = try? decoder.singleValueContainer() {
                if single.decodeNil() {
                    self.isPresent = false
                    return
                }
                if let boolValue = try? single.decode(Bool.self) {
                    self.isPresent = boolValue
                    return
                }
                if let stringValue = try? single.decode(String.self) {
                    self.isPresent = !stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    return
                }
                if (try? single.decode(Int64.self)) != nil || (try? single.decode(Double.self)) != nil {
                    self.isPresent = true
                    return
                }
            }

            if var unkeyed = try? decoder.unkeyedContainer() {
                var count = 0
                while !unkeyed.isAtEnd {
                    _ = try unkeyed.decode(AnyDecodableDiscard.self)
                    count += 1
                }
                self.isPresent = count > 0
                return
            }

            if let keyed = try? decoder.container(keyedBy: DynamicCodingKey.self) {
                self.isPresent = !keyed.allKeys.isEmpty
                return
            }

            self.isPresent = false
        }
    }

    /// Decodes `precheck` presence strictly: only a non-empty string (redacted to `"1"`)
    /// or a JSON object containing a non-empty string `"command"` (redacted to `"1"`)
    /// counts as present. Arbitrary non-empty objects like `{"timeout": 30}` evaluate to `false`.
    private struct PrecheckPresenceOnly: Decodable {
        let isPresent: Bool

        private enum CodingKeys: String, CodingKey {
            case command
        }

        init(from decoder: Decoder) throws {
            if let single = try? decoder.singleValueContainer() {
                if single.decodeNil() {
                    self.isPresent = false
                    return
                }
                if let stringValue = try? single.decode(String.self) {
                    self.isPresent = !stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    return
                }
                if (try? single.decode(Bool.self)) != nil
                    || (try? single.decode(Int64.self)) != nil
                    || (try? single.decode(Double.self)) != nil {
                    self.isPresent = false
                    return
                }
            }

            if let keyed = try? decoder.container(keyedBy: CodingKeys.self) {
                if let commandText = try? keyed.decodeIfPresent(String.self, forKey: .command) {
                    self.isPresent = !commandText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                } else {
                    self.isPresent = false
                }
                return
            }

            self.isPresent = false
        }
    }

    private struct OrcaAutomationWire: Decodable, Sendable {
        let id: String
        let name: String?
        let enabled: Bool?
        let disabled: Bool?
        let paused: Bool?
        let status: String?
        let rrule: String?
        let precheck: PrecheckPresenceOnly?
        let once: TriggerPresenceOnly?
        let on: TriggerPresenceOnly?

        // `prompt` is intentionally excluded from `CodingKeys` and already overwritten in place.
        private enum CodingKeys: String, CodingKey {
            case id
            case name
            case enabled
            case disabled
            case paused
            case status
            case rrule
            case precheck
            case once
            case on
        }
    }

    /// Single-pass envelope supporting `[...]`, `{"automations": [...]}`, and
    /// `{"result": {"automations": [...]}}` in one `JSONDecoder.decode` invocation.
    private struct OrcaAutomationsEnvelope: Decodable {
        let automations: [OrcaAutomationWire]

        private enum RootKeys: String, CodingKey {
            case automations
            case result
        }

        private enum ResultKeys: String, CodingKey {
            case automations
        }

        init(from decoder: Decoder) throws {
            if var unkeyed = try? decoder.unkeyedContainer() {
                var items: [OrcaAutomationWire] = []
                while !unkeyed.isAtEnd {
                    items.append(try unkeyed.decode(OrcaAutomationWire.self))
                }
                self.automations = items
                return
            }

            let container = try decoder.container(keyedBy: RootKeys.self)
            if container.contains(.automations) {
                self.automations = try container.decode([OrcaAutomationWire].self, forKey: .automations)
                return
            }
            if container.contains(.result) {
                let nested = try container.nestedContainer(keyedBy: ResultKeys.self, forKey: .result)
                self.automations = try nested.decode([OrcaAutomationWire].self, forKey: .automations)
                return
            }

            throw DecodingError.keyNotFound(
                RootKeys.automations,
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Expected top-level array, `automations`, or `result.automations`."
                )
            )
        }
    }

    private static func redactAndDecodeAutomations(fromCopyOf data: Data) -> [OrcaAutomationWire]? {
        guard !data.isEmpty, data.count <= maximumStdoutBytes else {
            return nil
        }
        let rawBuffer = UnsafeMutableRawBufferPointer.allocate(byteCount: data.count, alignment: 1)
        defer {
            if let base = rawBuffer.baseAddress {
                _ = Darwin.memset_s(base, rawBuffer.count, 0, rawBuffer.count)
            }
            rawBuffer.deallocate()
        }
        data.copyBytes(to: rawBuffer)

        guard let base = rawBuffer.baseAddress else { return nil }
        let byteBuffer = UnsafeMutableBufferPointer(
            start: base.assumingMemoryBound(to: UInt8.self),
            count: rawBuffer.count
        )
        guard redactSensitiveJSONBytesInPlace(byteBuffer) else {
            return nil
        }
        return decodeAutomationsSinglePass(fromRedactedBuffer: byteBuffer)
    }

    private static func decodeAutomationsSinglePass(
        fromRedactedBuffer buffer: UnsafeMutableBufferPointer<UInt8>
    ) -> [OrcaAutomationWire]? {
        guard let base = buffer.baseAddress, buffer.count > 0 else {
            return nil
        }
        let noCopyData = Data(bytesNoCopy: base, count: buffer.count, deallocator: .none)
        let decoder = JSONDecoder()
        guard let envelope = try? decoder.decode(OrcaAutomationsEnvelope.self, from: noCopyData) else {
            return nil
        }
        return envelope.automations
    }

    // MARK: - Evaluation & Schedule Parsing

    private static func isWireEnabled(_ wire: OrcaAutomationWire) -> Bool {
        if let enabled = wire.enabled {
            return enabled
        }
        if wire.disabled == true || wire.paused == true {
            return false
        }
        if let status = wire.status?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           status == "disabled" || status == "paused" || status == "inactive" {
            return false
        }
        return true
    }

    private static func evaluateAutomation(_ wire: OrcaAutomationWire) -> AutomationPrecheckFinding {
        let cleanedID = sanitizeDisplayName(wire.id, maximumLength: 120)
        let rawName = wire.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let chosenName = (rawName?.isEmpty == false ? rawName! : cleanedID)
        let displayName = sanitizeDisplayName(chosenName, maximumLength: 120)

        let hasEventTrigger = wire.on?.isPresent == true
        let hasOnceTrigger = wire.once?.isPresent == true
        if hasEventTrigger || hasOnceTrigger {
            return AutomationPrecheckFinding(
                id: cleanedID,
                displayName: displayName,
                minimumIntervalSeconds: nil,
                state: .notApplicable,
                reasons: []
            )
        }

        guard let rrule = wire.rrule,
              let minInterval = minimumIntervalSeconds(forSchedule: rrule) else {
            return AutomationPrecheckFinding(
                id: cleanedID,
                displayName: displayName,
                minimumIntervalSeconds: nil,
                state: .uncertain,
                reasons: [.unrecognizedSchedule]
            )
        }

        let isEnabled = isWireEnabled(wire)
        if isEnabled && minInterval <= highFrequencyThresholdSeconds {
            let hasPrecheck = wire.precheck?.isPresent == true
            return AutomationPrecheckFinding(
                id: cleanedID,
                displayName: displayName,
                minimumIntervalSeconds: minInterval,
                state: hasPrecheck ? .gated : .missingPrecheck,
                reasons: []
            )
        }

        return AutomationPrecheckFinding(
            id: cleanedID,
            displayName: displayName,
            minimumIntervalSeconds: minInterval,
            state: .notApplicable,
            reasons: []
        )
    }

    /// Parses either an RFC 5545 `RRULE` string or a standard 5-field Cron expression (`<min> <hour> * * <dow>`).
    internal static func minimumIntervalSeconds(forSchedule raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let upper = trimmed.uppercased()
        if upper.hasPrefix("RRULE:") || upper.contains("FREQ=") {
            return parseRRuleMinimumIntervalSeconds(upper)
        }

        return parseFiveFieldCronMinimumIntervalSeconds(trimmed)
    }

    private static func parsePositiveASCIIDigits(_ raw: String) -> Int? {
        guard !raw.isEmpty,
              raw.unicodeScalars.allSatisfy({ $0.value >= 0x30 && $0.value <= 0x39 }),
              let value = Int(raw),
              value >= 1 else {
            return nil
        }
        return value
    }

    private static func safeMultiply(_ lhs: Int, _ rhs: Int) -> Int? {
        let (product, overflow) = lhs.multipliedReportingOverflow(by: rhs)
        return overflow ? nil : product
    }

    private static func safeAdd(_ lhs: Int, _ rhs: Int) -> Int? {
        let (sum, overflow) = lhs.addingReportingOverflow(rhs)
        return overflow ? nil : sum
    }

    private static func safeSubtract(_ lhs: Int, _ rhs: Int) -> Int? {
        let (diff, overflow) = lhs.subtractingReportingOverflow(rhs)
        return overflow ? nil : diff
    }

    private static func validatedIntervalSeconds(_ seconds: Int?) -> Int? {
        guard let seconds, seconds >= 1, seconds <= maximumScheduleIntervalSeconds else {
            return nil
        }
        return seconds
    }

    private static func parseRRuleMinimumIntervalSeconds(_ upper: String) -> Int? {
        let body = upper.hasPrefix("RRULE:") ? String(upper.dropFirst(6)) : upper
        let parts = body.split(separator: ";", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return nil }

        var params: [String: String] = [:]
        for part in parts {
            let piece = part.trimmingCharacters(in: .whitespaces)
            if piece.isEmpty {
                continue
            }
            guard let eqIdx = piece.firstIndex(of: "=") else {
                return nil
            }
            let key = String(piece[..<eqIdx]).trimmingCharacters(in: .whitespaces)
            let value = String(piece[piece.index(after: eqIdx)...]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty, !value.isEmpty, params[key] == nil else {
                return nil
            }
            params[key] = value
        }

        guard let freq = params["FREQ"] else {
            return nil
        }

        let interval: Int
        if let rawInterval = params["INTERVAL"] {
            guard let parsed = parsePositiveASCIIDigits(rawInterval) else {
                return nil
            }
            interval = parsed
        } else {
            interval = 1
        }

        var byMinutes: [Int]?
        if let rawByMinute = params["BYMINUTE"] {
            guard let parsed = parseIntegerList(rawByMinute, range: 0...59) else {
                return nil
            }
            byMinutes = parsed
        }

        var byHours: [Int]?
        if let rawByHour = params["BYHOUR"] {
            guard let parsed = parseIntegerList(rawByHour, range: 0...23) else {
                return nil
            }
            byHours = parsed
        }

        var byDays: [Int]?
        if let rawByDay = params["BYDAY"] {
            guard let parsed = parseRRuleByDay(rawByDay) else {
                return nil
            }
            byDays = parsed
        }

        switch freq {
        case "SECONDLY":
            return validatedIntervalSeconds(interval)

        case "MINUTELY":
            guard let intervalSeconds = safeMultiply(interval, 60) else {
                return nil
            }
            if let hours = byHours {
                let mins = byMinutes ?? Array(0...59)
                let dayMinutes = cartesianDayMinutes(hours: hours, minutes: mins)
                guard !dayMinutes.isEmpty,
                      let cyclicGapMins = safeMinCyclicGap(sortedValues: dayMinutes, period: 1_440),
                      let cyclicSeconds = safeMultiply(cyclicGapMins, 60) else {
                    return nil
                }
                if interval == 1 {
                    return validatedIntervalSeconds(cyclicSeconds)
                }
                return validatedIntervalSeconds(max(intervalSeconds, cyclicSeconds))
            }
            if let mins = byMinutes, interval == 1 {
                guard let cyclicGapMins = safeMinCyclicGap(sortedValues: mins, period: 60),
                      let cyclicSeconds = safeMultiply(cyclicGapMins, 60) else {
                    return nil
                }
                return validatedIntervalSeconds(cyclicSeconds)
            }
            return validatedIntervalSeconds(intervalSeconds)

        case "HOURLY":
            if let hours = byHours {
                // Without DTSTART, `FREQ=HOURLY;INTERVAL>1;BYHOUR=...` cannot be closed deterministically.
                guard interval == 1 else {
                    return nil
                }
                let dayMinutes = buildDayMinutes(byHours: hours, byMinutes: byMinutes)
                guard !dayMinutes.isEmpty,
                      let gapMins = safeMinCyclicGap(sortedValues: dayMinutes, period: 1_440),
                      let seconds = safeMultiply(gapMins, 60) else {
                    return nil
                }
                return validatedIntervalSeconds(seconds)
            }
            if let mins = byMinutes, !mins.isEmpty {
                if interval == 1 {
                    guard let gapMins = safeMinCyclicGap(sortedValues: mins, period: 60),
                          let seconds = safeMultiply(gapMins, 60) else {
                        return nil
                    }
                    return validatedIntervalSeconds(seconds)
                }
                guard let cycleMins = safeMultiply(interval, 60),
                      let gapMins = safeMinSpanGap(sortedValues: mins, cycleLength: cycleMins),
                      let seconds = safeMultiply(gapMins, 60) else {
                    return nil
                }
                return validatedIntervalSeconds(seconds)
            }
            return validatedIntervalSeconds(safeMultiply(interval, 3_600))

        case "DAILY":
            let dayMinutes = buildDayMinutes(byHours: byHours, byMinutes: byMinutes)
            if interval == 1 {
                guard let gapMins = safeMinCyclicGap(sortedValues: dayMinutes, period: 1_440),
                      let seconds = safeMultiply(gapMins, 60) else {
                    return nil
                }
                return validatedIntervalSeconds(seconds)
            }
            guard let cycleMins = safeMultiply(interval, 1_440),
                  let gapMins = safeMinSpanGap(sortedValues: dayMinutes, cycleLength: cycleMins),
                  let seconds = safeMultiply(gapMins, 60) else {
                return nil
            }
            return validatedIntervalSeconds(seconds)

        case "WEEKLY":
            let days = byDays ?? [0]
            let dayMinutes = buildDayMinutes(byHours: byHours, byMinutes: byMinutes)
            var weekMinutes: [Int] = []
            weekMinutes.reserveCapacity(days.count * dayMinutes.count)
            for d in days {
                for m in dayMinutes {
                    weekMinutes.append(d * 1_440 + m)
                }
            }
            weekMinutes.sort()
            guard !weekMinutes.isEmpty else { return nil }
            if interval == 1 {
                guard let gapMins = safeMinCyclicGap(sortedValues: weekMinutes, period: 10_080),
                      let seconds = safeMultiply(gapMins, 60) else {
                    return nil
                }
                return validatedIntervalSeconds(seconds)
            }
            guard let cycleMins = safeMultiply(interval, 10_080),
                  let gapMins = safeMinSpanGap(sortedValues: weekMinutes, cycleLength: cycleMins),
                  let seconds = safeMultiply(gapMins, 60) else {
                return nil
            }
            return validatedIntervalSeconds(seconds)

        default:
            return nil
        }
    }

    private static func buildDayMinutes(byHours: [Int]?, byMinutes: [Int]?) -> [Int] {
        switch (byHours, byMinutes) {
        case (let hours?, let mins?):
            return cartesianDayMinutes(hours: hours, minutes: mins)
        case (let hours?, nil):
            return hours.map { $0 * 60 }
        case (nil, let mins?):
            return mins
        case (nil, nil):
            return [0]
        }
    }

    private static func cartesianDayMinutes(hours: [Int], minutes: [Int]) -> [Int] {
        var result: [Int] = []
        result.reserveCapacity(hours.count * minutes.count)
        for h in hours {
            for m in minutes {
                result.append(h * 60 + m)
            }
        }
        result.sort()
        return result
    }

    private static func parseIntegerList(_ raw: String, range: ClosedRange<Int>) -> [Int]? {
        let tokens = raw.split(separator: ",", omittingEmptySubsequences: false)
        guard !tokens.isEmpty else { return nil }
        var values = Set<Int>()
        for token in tokens {
            let trimmed = token.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty,
                  trimmed.unicodeScalars.allSatisfy({ $0.value >= 0x30 && $0.value <= 0x39 }),
                  let num = Int(trimmed),
                  range.contains(num) else {
                return nil
            }
            values.insert(num)
        }
        return values.sorted()
    }

    private static func parseRRuleByDay(_ raw: String) -> [Int]? {
        let dayMap: [String: Int] = [
            "SU": 0, "MO": 1, "TU": 2, "WE": 3, "TH": 4, "FR": 5, "SA": 6
        ]
        let tokens = raw.split(separator: ",", omittingEmptySubsequences: false)
        guard !tokens.isEmpty else { return nil }
        var days = Set<Int>()
        for token in tokens {
            let s = token.trimmingCharacters(in: .whitespaces)
            guard s.count >= 2 else { return nil }
            let suffix = String(s.suffix(2))
            guard let dayIndex = dayMap[suffix] else { return nil }
            let prefix = String(s.dropLast(2))
            if !prefix.isEmpty, Int(prefix) == nil {
                return nil
            }
            days.insert(dayIndex)
        }
        return days.sorted()
    }

    private static func parseFiveFieldCronMinimumIntervalSeconds(_ raw: String) -> Int? {
        let fields = raw.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard fields.count == 5 else {
            return nil
        }

        // Only handle standard `<min> <hour> * * <dow>` deterministically.
        guard fields[2] == "*", fields[3] == "*" else {
            return nil
        }

        guard let minutes = parseCronField(fields[0], range: 0...59, nameMap: [:]),
              let hours = parseCronField(fields[1], range: 0...23, nameMap: [:]),
              let rawDow = parseCronField(
                fields[4],
                range: 0...7,
                nameMap: [
                    "SUN": 0, "MON": 1, "TUE": 2, "WED": 3, "THU": 4, "FRI": 5, "SAT": 6
                ]
              ) else {
            return nil
        }

        let dows = Set(rawDow.map { $0 == 7 ? 0 : $0 }).sorted()
        guard !minutes.isEmpty, !hours.isEmpty, !dows.isEmpty else {
            return nil
        }

        let dayMinutes = cartesianDayMinutes(hours: hours, minutes: minutes)
        if dows.count == 7 {
            guard let gapMins = safeMinCyclicGap(sortedValues: dayMinutes, period: 1_440),
                  let seconds = safeMultiply(gapMins, 60) else {
                return nil
            }
            return validatedIntervalSeconds(seconds)
        }

        var weekMinutes: [Int] = []
        weekMinutes.reserveCapacity(dows.count * dayMinutes.count)
        for d in dows {
            for m in dayMinutes {
                weekMinutes.append(d * 1_440 + m)
            }
        }
        weekMinutes.sort()
        guard let gapMins = safeMinCyclicGap(sortedValues: weekMinutes, period: 10_080),
              let seconds = safeMultiply(gapMins, 60) else {
            return nil
        }
        return validatedIntervalSeconds(seconds)
    }

    private static func parseCronField(
        _ field: String,
        range: ClosedRange<Int>,
        nameMap: [String: Int]
    ) -> [Int]? {
        let segments = field.split(separator: ",", omittingEmptySubsequences: false)
        guard !segments.isEmpty else { return nil }

        var values = Set<Int>()
        for rawSeg in segments {
            let seg = rawSeg.trimmingCharacters(in: .whitespaces).uppercased()
            guard !seg.isEmpty else { return nil }

            let stepParts = seg.split(separator: "/", omittingEmptySubsequences: false)
            guard stepParts.count == 1 || stepParts.count == 2 else { return nil }

            let step: Int
            if stepParts.count == 2 {
                guard let parsedStep = parsePositiveASCIIDigits(String(stepParts[1])),
                      parsedStep <= maximumCronStep else {
                    return nil
                }
                step = parsedStep
            } else {
                step = 1
            }

            let base = String(stepParts[0])
            if base == "*" {
                var v = range.lowerBound
                while v <= range.upperBound {
                    values.insert(v)
                    guard let next = safeAdd(v, step) else { return nil }
                    v = next
                }
            } else if base.contains("-") {
                let bounds = base.split(separator: "-", omittingEmptySubsequences: false)
                guard bounds.count == 2,
                      let start = parseCronAtom(String(bounds[0]), range: range, nameMap: nameMap),
                      let end = parseCronAtom(String(bounds[1]), range: range, nameMap: nameMap),
                      start <= end else {
                    return nil
                }
                var v = start
                while v <= end {
                    values.insert(v)
                    guard let next = safeAdd(v, step) else { return nil }
                    v = next
                }
            } else {
                guard let single = parseCronAtom(base, range: range, nameMap: nameMap) else {
                    return nil
                }
                if stepParts.count == 2 {
                    var v = single
                    while v <= range.upperBound {
                        values.insert(v)
                        guard let next = safeAdd(v, step) else { return nil }
                        v = next
                    }
                } else {
                    values.insert(single)
                }
            }
        }

        return values.sorted()
    }

    private static func parseCronAtom(
        _ token: String,
        range: ClosedRange<Int>,
        nameMap: [String: Int]
    ) -> Int? {
        if let mapped = nameMap[token], range.contains(mapped) {
            return mapped
        }
        if !token.isEmpty,
           token.unicodeScalars.allSatisfy({ $0.value >= 0x30 && $0.value <= 0x39 }),
           let num = Int(token),
           range.contains(num) {
            return num
        }
        return nil
    }

    private static func safeMinCyclicGap(sortedValues: [Int], period: Int) -> Int? {
        guard !sortedValues.isEmpty else { return period }
        if sortedValues.count == 1 {
            return period
        }
        guard let wrapDiff = safeSubtract(period, sortedValues[sortedValues.count - 1]),
              var best = safeAdd(wrapDiff, sortedValues[0]),
              best > 0 else {
            return nil
        }
        for i in 1..<sortedValues.count {
            guard let diff = safeSubtract(sortedValues[i], sortedValues[i - 1]) else {
                return nil
            }
            if diff > 0 && diff < best {
                best = diff
            }
        }
        return best
    }

    private static func safeMinSpanGap(sortedValues: [Int], cycleLength: Int) -> Int? {
        guard !sortedValues.isEmpty else { return cycleLength }
        if sortedValues.count == 1 {
            return cycleLength
        }
        guard let wrapDiff = safeSubtract(cycleLength, sortedValues[sortedValues.count - 1]),
              var best = safeAdd(wrapDiff, sortedValues[0]),
              best > 0 else {
            return nil
        }
        for i in 1..<sortedValues.count {
            guard let diff = safeSubtract(sortedValues[i], sortedValues[i - 1]) else {
                return nil
            }
            if diff > 0 && diff < best {
                best = diff
            }
        }
        return best
    }

    private static func sanitizeDisplayName(_ raw: String, maximumLength: Int) -> String {
        var cleaned = String()
        cleaned.reserveCapacity(min(raw.count, maximumLength))
        for scalar in raw.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F {
                continue
            }
            if CharacterSet.controlCharacters.contains(scalar) {
                continue
            }
            cleaned.unicodeScalars.append(scalar)
        }
        let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= maximumLength {
            return trimmed
        }
        return String(trimmed.prefix(maximumLength))
    }
}

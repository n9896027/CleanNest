import Darwin
import Foundation

public enum MemoryPressureLevel: String, Codable, Equatable, Sendable {
    case normal
    case warning
    case critical
    case unknown

    public init(reportedValue: String?) {
        switch reportedValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "normal", "green", "ok":
            self = .normal
        case "warn", "warning", "yellow":
            self = .warning
        case "critical", "red", "urgent":
            self = .critical
        default:
            self = .unknown
        }
    }

    public var displayName: String {
        switch self {
        case .normal: return "正常"
        case .warning: return "警告"
        case .critical: return "严重"
        case .unknown: return "未知"
        }
    }
}

public struct SystemMemoryProbeSnapshot: Equatable, Sendable {
    public let compressedBytes: Int64?
    public let cachedBytes: Int64?
    public let pressureLevel: MemoryPressureLevel
    public let swapUsedBytes: Int64?
    public let swapTotalBytes: Int64?

    public init(
        compressedBytes: Int64?,
        pressureLevel: MemoryPressureLevel,
        swapUsedBytes: Int64? = nil,
        swapTotalBytes: Int64? = nil,
        cachedBytes: Int64? = nil
    ) {
        self.compressedBytes = compressedBytes
        self.cachedBytes = cachedBytes
        self.pressureLevel = pressureLevel
        self.swapUsedBytes = swapUsedBytes
        self.swapTotalBytes = swapTotalBytes
    }
}

public enum SystemMemoryProbe {
    public static func sample() -> SystemMemoryProbeSnapshot {
        let vmCounts = vmCompressedAndCachedBytes()
        let swap = swapUsage()
        return SystemMemoryProbeSnapshot(
            compressedBytes: vmCounts?.compressedBytes,
            pressureLevel: currentPressureLevel(),
            swapUsedBytes: swap?.usedBytes,
            swapTotalBytes: swap?.totalBytes,
            cachedBytes: vmCounts?.cachedBytes
        )
    }

    public static func pressureLevel() -> MemoryPressureLevel {
        currentPressureLevel()
    }

    private static func vmCompressedAndCachedBytes() -> (compressedBytes: Int64, cachedBytes: Int64)? {
        var statistics = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let result = withUnsafeMutablePointer(to: &statistics) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(CleanNestMachHost.port, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let pageSize = CleanNestMachHost.pageSize
        let (compressedRaw, compressedOverflow) = UInt64(statistics.compressor_page_count)
            .multipliedReportingOverflow(by: pageSize)
        let compressedBytes = compressedOverflow ? Int64.max : clampedInt64(compressedRaw)

        let cachedPages = UInt64(statistics.external_page_count) &+ UInt64(statistics.purgeable_count)
        let (cachedRaw, cachedOverflow) = cachedPages.multipliedReportingOverflow(by: pageSize)
        let cachedBytes = cachedOverflow ? Int64.max : clampedInt64(cachedRaw)

        return (compressedBytes: compressedBytes, cachedBytes: cachedBytes)
    }

    private static func currentPressureLevel() -> MemoryPressureLevel {
        var rawLevel: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let result = sysctlbyname(
            "kern.memorystatus_vm_pressure_level",
            &rawLevel,
            &size,
            nil,
            0
        )
        guard result == 0, size == MemoryLayout<Int32>.size else { return .unknown }
        switch rawLevel {
        case 1: return .normal
        case 2: return .warning
        case 4: return .critical
        default: return .unknown
        }
    }

    private static func swapUsage() -> (usedBytes: Int64, totalBytes: Int64)? {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        let result = sysctlbyname("vm.swapusage", &usage, &size, nil, 0)
        guard result == 0, size == MemoryLayout<xsw_usage>.size else { return nil }
        return (clampedInt64(usage.xsu_used), clampedInt64(usage.xsu_total))
    }

    private static func clampedInt64(_ value: UInt64) -> Int64 {
        value > UInt64(Int64.max) ? Int64.max : Int64(value)
    }
}

public struct ProcessIdentityKey: Hashable, Sendable {
    public let pid: Int32
    public let startSeconds: UInt64
    public let startMicroseconds: UInt64

    public init(pid: Int32, startSeconds: UInt64, startMicroseconds: UInt64) {
        self.pid = pid
        self.startSeconds = startSeconds
        self.startMicroseconds = startMicroseconds
    }
}

public struct ProcessCPUTimeReading: Equatable, Sendable {
    public let userTicks: UInt64
    public let systemTicks: UInt64

    public init(userTicks: UInt64, systemTicks: UInt64) {
        self.userTicks = userTicks
        self.systemTicks = systemTicks
    }
}

public enum ProcessCPUMath {
    public static let hostTimebase: (numer: UInt32, denom: UInt32) = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        if info.denom == 0 {
            return (1, 1)
        }
        return (info.numer, info.denom)
    }()

    /// Computes per-process CPU utilization (%) from two Mach-tick CPU time
    /// readings and monotonic elapsed nanoseconds. Uses Activity Monitor scale
    /// (100% = one fully utilized logical core, capped at `maxLogicalCPUs * 100`).
    public static func cpuPercent(
        previous: ProcessCPUTimeReading,
        current: ProcessCPUTimeReading,
        elapsedNanoseconds: UInt64,
        timebaseNumer: UInt32 = hostTimebase.numer,
        timebaseDenom: UInt32 = hostTimebase.denom,
        maxLogicalCPUs: Int? = nil
    ) -> Double? {
        guard elapsedNanoseconds > 0, timebaseDenom > 0 else { return nil }
        guard current.userTicks >= previous.userTicks,
              current.systemTicks >= previous.systemTicks else { return nil }
        let deltaUser = current.userTicks - previous.userTicks
        let deltaSystem = current.systemTicks - previous.systemTicks
        let (deltaTicks, overflowed) = deltaUser.addingReportingOverflow(deltaSystem)
        guard !overflowed else { return nil }
        let cpuNanoseconds = Double(deltaTicks) * (Double(timebaseNumer) / Double(timebaseDenom))
        let rawPercent = (cpuNanoseconds / Double(elapsedNanoseconds)) * 100.0
        guard rawPercent.isFinite, rawPercent >= 0 else { return nil }
        if let maxLogicalCPUs, maxLogicalCPUs > 0 {
            return min(rawPercent, Double(maxLogicalCPUs) * 100.0)
        }
        return rawPercent
    }
}

public struct MemoryProcessSnapshot: Identifiable, Equatable, Sendable {
    public let pid: Int32
    public let parentPID: Int32
    public let name: String
    public let applicationName: String?
    public let executablePath: String?
    public let physicalFootprintBytes: Int64
    public let residentBytes: Int64
    public let wiredBytes: Int64
    public let cpuPercent: Double?
    public let ownerUserID: UInt32
    public let startSeconds: UInt64
    public let startMicroseconds: UInt64
    public let purpose: String
    public let terminationImpact: String
    public let protectionReason: String?

    public var id: String {
        "\(pid):\(startSeconds):\(startMicroseconds)"
    }

    public var identityKey: ProcessIdentityKey {
        ProcessIdentityKey(
            pid: pid,
            startSeconds: startSeconds,
            startMicroseconds: startMicroseconds
        )
    }

    public var canTerminate: Bool { protectionReason == nil }

    public init(
        pid: Int32,
        parentPID: Int32,
        name: String,
        applicationName: String?,
        executablePath: String?,
        physicalFootprintBytes: Int64,
        residentBytes: Int64,
        cpuPercent: Double? = nil,
        ownerUserID: UInt32,
        startSeconds: UInt64,
        startMicroseconds: UInt64,
        purpose: String,
        terminationImpact: String,
        protectionReason: String?,
        wiredBytes: Int64 = 0
    ) {
        self.pid = pid
        self.parentPID = parentPID
        self.name = name
        self.applicationName = applicationName
        self.executablePath = executablePath
        self.physicalFootprintBytes = physicalFootprintBytes
        self.residentBytes = residentBytes
        self.wiredBytes = max(0, wiredBytes)
        self.cpuPercent = cpuPercent
        self.ownerUserID = ownerUserID
        self.startSeconds = startSeconds
        self.startMicroseconds = startMicroseconds
        self.purpose = purpose
        self.terminationImpact = terminationImpact
        self.protectionReason = protectionReason
    }
}

public enum MemoryProcessTerminationResult: Equatable, Sendable {
    case terminated
    case stillRunning
    case alreadyExited
    case identityChanged
    case refused(String)
    case failed(String)
}

public struct ProcessMemoryInspector: Sendable {
    public struct ProcessSampleBaseline: Sendable {
        public let capturedUptimeNanoseconds: UInt64
        public let cpuTimes: [ProcessIdentityKey: ProcessCPUTimeReading]

        public init(
            capturedUptimeNanoseconds: UInt64,
            cpuTimes: [ProcessIdentityKey: ProcessCPUTimeReading]
        ) {
            self.capturedUptimeNanoseconds = capturedUptimeNanoseconds
            self.cpuTimes = cpuTimes
        }
    }

    private let currentUserID: UInt32
    private let currentProcessID: Int32
    private let protectedAncestorPIDs: Set<Int32>

    public init() {
        let currentPID = getpid()
        currentUserID = UInt32(getuid())
        currentProcessID = currentPID
        protectedAncestorPIDs = Self.ancestorPIDs(startingAt: currentPID)
    }

    public func topProcesses(limit: Int = 12) -> [MemoryProcessSnapshot] {
        guard limit > 0 else { return [] }
        let ranked = allProcessIDs().compactMap { pid -> (pid: Int32, info: proc_bsdinfo, memory: (physicalFootprint: Int64, resident: Int64, wired: Int64))? in
            guard pid > 0, let info = Self.bsdInfo(pid: pid) else { return nil }
            let usage = Self.resourceUsage(pid: pid)
            return (pid, info, (usage.physicalFootprint, usage.resident, usage.wired))
        }
        .sorted {
            if $0.memory.physicalFootprint == $1.memory.physicalFootprint {
                return $0.pid < $1.pid
            }
            return $0.memory.physicalFootprint > $1.memory.physicalFootprint
        }
        return ranked.prefix(limit).map { entry in
            makeSnapshot(pid: entry.pid, info: entry.info, memory: entry.memory, cpuPercent: nil)
        }
    }

    public func captureCPUBaseline(
        atUptimeNanoseconds uptimeNanoseconds: UInt64 = DispatchTime.now().uptimeNanoseconds
    ) -> ProcessSampleBaseline {
        var cpuTimes: [ProcessIdentityKey: ProcessCPUTimeReading] = [:]
        let pids = allProcessIDs()
        cpuTimes.reserveCapacity(pids.count)
        for pid in pids where pid > 0 {
            guard let info = Self.bsdInfo(pid: pid) else { continue }
            guard let reading = Self.cpuTimeOnly(pid: pid) else { continue }
            let key = ProcessIdentityKey(
                pid: pid,
                startSeconds: info.pbi_start_tvsec,
                startMicroseconds: info.pbi_start_tvusec
            )
            cpuTimes[key] = reading
        }
        return ProcessSampleBaseline(
            capturedUptimeNanoseconds: uptimeNanoseconds,
            cpuTimes: cpuTimes
        )
    }

    /// Samples per-process memory footprint and live CPU% deltas natively via
    /// `proc_pid_rusage` without spawning external `top`/`ps` commands.
    public func sampleProcesses(
        previousBaseline: ProcessSampleBaseline?,
        topMemoryLimit: Int = 40,
        topCPULimit: Int = 40,
        logicalCPUCount: Int = ProcessInfo.processInfo.processorCount,
        atUptimeNanoseconds nowNanoseconds: UInt64 = DispatchTime.now().uptimeNanoseconds
    ) -> (processes: [MemoryProcessSnapshot], nextBaseline: ProcessSampleBaseline) {
        let elapsedNanoseconds: UInt64?
        if let previousBaseline,
           nowNanoseconds > previousBaseline.capturedUptimeNanoseconds,
           nowNanoseconds - previousBaseline.capturedUptimeNanoseconds >= 50_000_000 {
            elapsedNanoseconds = nowNanoseconds - previousBaseline.capturedUptimeNanoseconds
        } else {
            elapsedNanoseconds = nil
        }

        struct RawEntry {
            let pid: Int32
            let info: proc_bsdinfo
            let identityKey: ProcessIdentityKey
            let physicalFootprint: Int64
            let resident: Int64
            let wired: Int64
            let cpuPercent: Double?
        }

        let pids = allProcessIDs()
        var nextTimes: [ProcessIdentityKey: ProcessCPUTimeReading] = [:]
        nextTimes.reserveCapacity(pids.count)
        var rawEntries: [RawEntry] = []
        rawEntries.reserveCapacity(pids.count)

        for pid in pids where pid > 0 {
            guard let info = Self.bsdInfo(pid: pid) else { continue }
            let usage = Self.resourceUsage(pid: pid)
            let key = ProcessIdentityKey(
                pid: pid,
                startSeconds: info.pbi_start_tvsec,
                startMicroseconds: info.pbi_start_tvusec
            )
            var cpuPercent: Double?
            if let currentCPU = usage.cpuTime {
                nextTimes[key] = currentCPU
                if let elapsedNanoseconds,
                   let previousCPU = previousBaseline?.cpuTimes[key] {
                    cpuPercent = ProcessCPUMath.cpuPercent(
                        previous: previousCPU,
                        current: currentCPU,
                        elapsedNanoseconds: elapsedNanoseconds,
                        maxLogicalCPUs: logicalCPUCount
                    )
                }
            }
            rawEntries.append(
                RawEntry(
                    pid: pid,
                    info: info,
                    identityKey: key,
                    physicalFootprint: usage.physicalFootprint,
                    resident: usage.resident,
                    wired: usage.wired,
                    cpuPercent: cpuPercent
                )
            )
        }

        let nextBaseline = ProcessSampleBaseline(
            capturedUptimeNanoseconds: nowNanoseconds,
            cpuTimes: nextTimes
        )

        var selectedKeys = Set<ProcessIdentityKey>()
        var selectedEntries: [RawEntry] = []

        if topMemoryLimit > 0 {
            let byMemory = rawEntries.sorted { lhs, rhs in
                if lhs.physicalFootprint == rhs.physicalFootprint { return lhs.pid < rhs.pid }
                return lhs.physicalFootprint > rhs.physicalFootprint
            }
            for entry in byMemory.prefix(topMemoryLimit) {
                if selectedKeys.insert(entry.identityKey).inserted {
                    selectedEntries.append(entry)
                }
            }
        }

        if topCPULimit > 0, elapsedNanoseconds != nil {
            let byCPU = rawEntries.sorted { lhs, rhs in
                let leftCPU = lhs.cpuPercent ?? -1
                let rightCPU = rhs.cpuPercent ?? -1
                if leftCPU == rightCPU {
                    if lhs.physicalFootprint == rhs.physicalFootprint { return lhs.pid < rhs.pid }
                    return lhs.physicalFootprint > rhs.physicalFootprint
                }
                return leftCPU > rightCPU
            }
            for entry in byCPU.prefix(topCPULimit) {
                if selectedKeys.insert(entry.identityKey).inserted {
                    selectedEntries.append(entry)
                }
            }
        }

        selectedEntries.sort { lhs, rhs in
            if lhs.physicalFootprint == rhs.physicalFootprint { return lhs.pid < rhs.pid }
            return lhs.physicalFootprint > rhs.physicalFootprint
        }

        let snapshots = selectedEntries.map { entry in
            makeSnapshot(
                pid: entry.pid,
                info: entry.info,
                memory: (entry.physicalFootprint, entry.resident, entry.wired),
                cpuPercent: entry.cpuPercent
            )
        }
        return (snapshots, nextBaseline)
    }

    public func processCount() -> Int? {
        let processIDs = allProcessIDs()
        return processIDs.isEmpty ? nil : processIDs.count
    }

    /// Returns executable paths for every currently visible process without an
    /// arbitrary count cap (used by read-only active-bundle cross-checks).
    public func runningExecutablePaths() -> [String] {
        var paths: [String] = []
        let processIDs = allProcessIDs()
        paths.reserveCapacity(processIDs.count)
        for pid in processIDs where pid > 0 {
            if let path = Self.executablePath(pid: pid), !path.isEmpty {
                paths.append(path)
            }
        }
        return paths
    }

    public func process(pid: Int32) -> MemoryProcessSnapshot? {
        guard pid > 0, let info = Self.bsdInfo(pid: pid) else { return nil }
        let usage = Self.resourceUsage(pid: pid)
        return makeSnapshot(
            pid: pid,
            info: info,
            memory: (usage.physicalFootprint, usage.resident, usage.wired),
            cpuPercent: nil
        )
    }

    private func makeSnapshot(
        pid: Int32,
        info: proc_bsdinfo,
        memory: (physicalFootprint: Int64, resident: Int64, wired: Int64),
        cpuPercent: Double?
    ) -> MemoryProcessSnapshot {
        let path = Self.executablePath(pid: pid)
        let processName = Self.processName(pid: pid, executablePath: path)
        let application = Self.applicationInfo(executablePath: path)
        let protection = protectionReason(
            pid: pid,
            info: info,
            name: processName,
            executablePath: path
        )
        let explanation = Self.explanation(
            name: processName,
            application: application,
            executablePath: path,
            protectionReason: protection
        )

        return MemoryProcessSnapshot(
            pid: pid,
            parentPID: Int32(bitPattern: info.pbi_ppid),
            name: processName,
            applicationName: application?.name,
            executablePath: path,
            physicalFootprintBytes: memory.physicalFootprint,
            residentBytes: memory.resident,
            cpuPercent: cpuPercent,
            ownerUserID: UInt32(info.pbi_uid),
            startSeconds: info.pbi_start_tvsec,
            startMicroseconds: info.pbi_start_tvusec,
            purpose: explanation.purpose,
            terminationImpact: explanation.impact,
            protectionReason: protection,
            wiredBytes: memory.wired
        )
    }

    public func terminate(
        _ snapshot: MemoryProcessSnapshot,
        force: Bool = false
    ) -> MemoryProcessTerminationResult {
        if let reason = snapshot.protectionReason {
            return .refused(reason)
        }
        guard let current = process(pid: snapshot.pid) else { return .alreadyExited }
        guard Self.sameIdentity(snapshot, current) else { return .identityChanged }
        if let reason = current.protectionReason {
            return .refused(reason)
        }

        let signalNumber = force ? SIGKILL : SIGTERM
        errno = 0
        guard Darwin.kill(snapshot.pid, signalNumber) == 0 else {
            switch errno {
            case ESRCH:
                return .alreadyExited
            case EPERM:
                return .failed("当前用户没有权限结束这个进程。")
            default:
                let detail = String(cString: strerror(errno))
                return .failed(CoreText.format("结束进程失败：%@", "\(detail)"))
            }
        }

        let deadline = DispatchTime.now().uptimeNanoseconds + 3_000_000_000
        while DispatchTime.now().uptimeNanoseconds < deadline {
            usleep(50_000)
            guard let observed = process(pid: snapshot.pid) else { return .terminated }
            guard Self.sameIdentity(snapshot, observed) else { return .identityChanged }
        }
        return .stillRunning
    }

    private func allProcessIDs() -> [Int32] {
        let estimatedCount = proc_listallpids(nil, 0)
        guard estimatedCount > 0 else { return [] }

        var capacity = max(Int(estimatedCount) + 64, 256)
        let maximumCapacity = 65_536
        while capacity <= maximumCapacity {
            var buffer = [pid_t](repeating: 0, count: capacity)
            let returnedCount = buffer.withUnsafeMutableBytes { bytes in
                proc_listallpids(bytes.baseAddress, Int32(bytes.count))
            }
            guard returnedCount >= 0 else { return [] }
            if Int(returnedCount) < capacity || capacity == maximumCapacity {
                let validCount = min(Int(returnedCount), capacity)
                var processIDs: [Int32] = []
                processIDs.reserveCapacity(validCount)
                for index in 0..<validCount where buffer[index] > 0 {
                    processIDs.append(Int32(buffer[index]))
                }
                return processIDs
            }
            capacity = min(capacity * 2, maximumCapacity)
        }
        return []
    }

    private func protectionReason(
        pid: Int32,
        info: proc_bsdinfo,
        name: String,
        executablePath: String?
    ) -> String? {
        if pid <= 1 { return "这是 macOS 核心进程，禁止结束。" }
        if pid == currentProcessID { return "这是 CleanNest 自身，禁止从应用内结束。" }
        if protectedAncestorPIDs.contains(pid) {
            return "这是启动 CleanNest 的上级进程，禁止结束。"
        }
        if UInt32(info.pbi_uid) != currentUserID {
            return "该进程不属于当前登录用户，CleanNest 不会尝试结束。"
        }
        if info.pbi_flags & UInt32(PROC_FLAG_SYSTEM) != 0 {
            return "这是 macOS 标记的系统进程，禁止结束。"
        }
        if Self.isCriticalService(name: name, executablePath: executablePath) {
            return "这是 macOS 关键服务或桌面组件，禁止结束。"
        }
        return nil
    }

    private static func sameIdentity(
        _ expected: MemoryProcessSnapshot,
        _ observed: MemoryProcessSnapshot
    ) -> Bool {
        expected.pid == observed.pid
            && expected.ownerUserID == observed.ownerUserID
            && expected.startSeconds == observed.startSeconds
            && expected.startMicroseconds == observed.startMicroseconds
            && expected.executablePath == observed.executablePath
    }

    private static func ancestorPIDs(startingAt currentPID: Int32) -> Set<Int32> {
        var result = Set<Int32>()
        var visited = Set<Int32>()
        var cursor = currentPID

        while cursor > 1, visited.insert(cursor).inserted {
            guard let info = bsdInfo(pid: cursor) else { break }
            let parent = Int32(bitPattern: info.pbi_ppid)
            guard parent > 0, parent != cursor else { break }
            result.insert(parent)
            cursor = parent
        }
        result.insert(0)
        result.insert(1)
        return result
    }

    private static func bsdInfo(pid: Int32) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let expectedSize = Int32(MemoryLayout<proc_bsdinfo>.size)
        let copied = withUnsafeMutablePointer(to: &info) {
            proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, $0, expectedSize)
        }
        guard copied == expectedSize, info.pbi_pid == UInt32(bitPattern: pid) else { return nil }
        return info
    }

    private static func cpuTimeOnly(pid: Int32) -> ProcessCPUTimeReading? {
        var usage = rusage_info_v4()
        let usageResult = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: Optional<UnsafeMutableRawPointer>.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        if usageResult == 0 {
            return ProcessCPUTimeReading(
                userTicks: usage.ri_user_time,
                systemTicks: usage.ri_system_time
            )
        }
        var taskInfo = proc_taskinfo()
        let expectedTaskSize = Int32(MemoryLayout<proc_taskinfo>.size)
        let taskResult = withUnsafeMutablePointer(to: &taskInfo) {
            proc_pidinfo(pid, PROC_PIDTASKINFO, 0, $0, expectedTaskSize)
        }
        guard taskResult == expectedTaskSize else { return nil }
        return ProcessCPUTimeReading(
            userTicks: taskInfo.pti_total_user,
            systemTicks: taskInfo.pti_total_system
        )
    }

    public static func memoryFootprint(
        pid: Int32
    ) -> (physicalFootprintBytes: Int64, residentBytes: Int64, wiredBytes: Int64)? {
        guard pid > 0 else { return nil }
        var usage = rusage_info_v4()
        let usageResult = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: Optional<UnsafeMutableRawPointer>.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        guard usageResult == 0 else { return nil }
        let footprint = clampedInt64(usage.ri_phys_footprint)
        let resident = clampedInt64(usage.ri_resident_size)
        let wired = clampedInt64(usage.ri_wired_size)
        guard footprint > 0 || resident > 0 else { return nil }
        return (
            physicalFootprintBytes: footprint > 0 ? footprint : resident,
            residentBytes: resident,
            wiredBytes: wired
        )
    }

    private static func resourceUsage(
        pid: Int32
    ) -> (physicalFootprint: Int64, resident: Int64, wired: Int64, cpuTime: ProcessCPUTimeReading?) {
        var usage = rusage_info_v4()
        let usageResult = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: Optional<UnsafeMutableRawPointer>.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }

        if usageResult == 0 {
            let rusageResident = clampedInt64(usage.ri_resident_size)
            let reportedFootprint = clampedInt64(usage.ri_phys_footprint)
            let reportedWired = clampedInt64(usage.ri_wired_size)
            let cpuTime = ProcessCPUTimeReading(
                userTicks: usage.ri_user_time,
                systemTicks: usage.ri_system_time
            )
            if reportedFootprint > 0 || rusageResident > 0 {
                return (
                    reportedFootprint > 0 ? reportedFootprint : rusageResident,
                    rusageResident,
                    reportedWired,
                    cpuTime
                )
            }
            var taskInfo = proc_taskinfo()
            let expectedTaskSize = Int32(MemoryLayout<proc_taskinfo>.size)
            let taskResult = withUnsafeMutablePointer(to: &taskInfo) {
                proc_pidinfo(pid, PROC_PIDTASKINFO, 0, $0, expectedTaskSize)
            }
            let taskResident = taskResult == expectedTaskSize ? clampedInt64(taskInfo.pti_resident_size) : 0
            return (taskResident, taskResident, 0, cpuTime)
        }

        var taskInfo = proc_taskinfo()
        let expectedTaskSize = Int32(MemoryLayout<proc_taskinfo>.size)
        let taskResult = withUnsafeMutablePointer(to: &taskInfo) {
            proc_pidinfo(pid, PROC_PIDTASKINFO, 0, $0, expectedTaskSize)
        }
        guard taskResult == expectedTaskSize else { return (0, 0, 0, nil) }
        let taskResident = clampedInt64(taskInfo.pti_resident_size)
        let cpuTime = ProcessCPUTimeReading(
            userTicks: taskInfo.pti_total_user,
            systemTicks: taskInfo.pti_total_system
        )
        return (taskResident, taskResident, 0, cpuTime)
    }

    private static func executablePath(pid: Int32) -> String? {
        withUnsafeTemporaryAllocation(of: CChar.self, capacity: Int(MAXPATHLEN) * 4) { buffer in
            guard let baseAddress = buffer.baseAddress else { return nil }
            let length = proc_pidpath(pid, baseAddress, UInt32(buffer.count))
            guard length > 0 else { return nil }
            baseAddress[min(Int(length), buffer.count - 1)] = 0
            return String(cString: baseAddress)
        }
    }

    static func resolveProcessName(reportedName: String?, executablePath: String?) -> String? {
        let execBasename: String?
        if let path = executablePath, !path.isEmpty {
            let last = URL(fileURLWithPath: path).lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
            execBasename = last.isEmpty ? nil : last
        } else {
            execBasename = nil
        }
        if let name = reportedName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            if let execBasename,
               execBasename.count > name.count,
               execBasename.hasPrefix(name) {
                return execBasename
            }
            return name
        }
        return execBasename
    }

    private static func processName(pid: Int32, executablePath: String?) -> String {
        let name: String? = withUnsafeTemporaryAllocation(of: CChar.self, capacity: 1_024) { buffer in
            guard let baseAddress = buffer.baseAddress else { return nil }
            let length = proc_name(pid, baseAddress, UInt32(buffer.count))
            guard length > 0 else { return nil }
            baseAddress[min(Int(length), buffer.count - 1)] = 0
            let trimmed = String(cString: baseAddress).trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let resolved = resolveProcessName(reportedName: name, executablePath: executablePath) {
            return resolved
        }
        return CoreText.format("进程 %@", "\(pid)")
    }

    private struct ApplicationInfo {
        let name: String
        let isHelper: Bool
    }

    private static func applicationInfo(executablePath: String?) -> ApplicationInfo? {
        guard let executablePath else { return nil }
        let components = URL(fileURLWithPath: executablePath).pathComponents
        guard let appIndex = components.firstIndex(where: { $0.lowercased().hasSuffix(".app") }) else {
            return nil
        }
        let component = components[appIndex]
        let name = String(component.dropLast(4))
        guard !name.isEmpty else { return nil }
        let laterComponents = components.dropFirst(appIndex + 1)
        let isHelper = laterComponents.contains { $0.lowercased().hasSuffix(".app") }
            || laterComponents.contains("Helpers")
            || laterComponents.contains("XPCServices")
        return ApplicationInfo(name: name, isHelper: isHelper)
    }

    private static func explanation(
        name: String,
        application: ApplicationInfo?,
        executablePath: String?,
        protectionReason: String?
    ) -> (purpose: String, impact: String) {
        let loweredName = name.lowercased()
        if loweredName.hasPrefix("python") {
            return (
                "Python 运行时；常见于本机 AI、数据处理或开发脚本。为保护隐私，CleanNest 未读取命令行参数，因此不能确认具体项目。",
                protectionReason == nil
                    ? "结束后，依赖它的本机模型、自动化或 Python 任务会中断；若它占用很多内存，请先确认本机 AI 当前没有在分析。"
                    : "受保护，不提供结束操作。"
            )
        }
        if loweredName.contains("webkit") {
            return (
                "WebKit 网页内容进程；通常由浏览器或 App 内嵌网页启动，同一个 App 可能有多个。",
                protectionReason == nil
                    ? "结束后，对应网页或内嵌界面可能关闭、变空白或自动重新载入，未提交的网页内容可能丢失。"
                    : "受保护，不提供结束操作。"
            )
        }
        if loweredName == "node" || loweredName.hasPrefix("node.") {
            return (
                "Node.js JavaScript 运行时；常见于开发工具、桌面 App 辅助服务或本地自动化。",
                protectionReason == nil
                    ? "结束后，依赖它的开发服务或自动化任务会中断；如果用途不明确，建议先不要结束。"
                    : "受保护，不提供结束操作。"
            )
        }
        switch loweredName {
        case "finder":
            return ("macOS 的文件管理器 Finder。", "受系统保护，不提供结束操作。")
        case "dock":
            return ("macOS 的 Dock 与应用切换桌面组件。", "受系统保护，不提供结束操作。")
        case "systemuiserver":
            return ("macOS 菜单栏系统状态组件。", "受系统保护，不提供结束操作。")
        default:
            break
        }

        if let application {
            if application.isHelper {
                let helperPurpose: String
                if loweredName.contains("renderer)") {
                    helperPurpose = CoreText.format("“%@”的界面渲染辅助进程（Renderer）。", "\(application.name)")
                } else if loweredName.contains("(gpu)") {
                    helperPurpose = CoreText.format("“%@”的图形与硬件加速辅助进程（GPU）。", "\(application.name)")
                } else if loweredName.contains("(plugin)") || loweredName.contains("(utility)") || loweredName.contains("(network)") {
                    helperPurpose = CoreText.format("“%@”的扩展或网络辅助进程。", "\(application.name)")
                } else {
                    helperPurpose = CoreText.format("“%@”的辅助进程；未读取命令行参数，无法确认更具体的职责。", "\(application.name)")
                }
                return (
                    helperPurpose,
                    protectionReason == nil
                        ? CoreText.format("结束后“%@”的相关功能可能中断，应用也可能自动重新启动它。", "\(application.name)")
                        : "受保护，不提供结束操作。"
                )
            }
            return (
                CoreText.format("“%@”的应用进程。", "\(application.name)"),
                protectionReason == nil
                    ? CoreText.format("结束后“%@”会关闭，未保存内容可能丢失。", "\(application.name)")
                    : "受保护，不提供结束操作。"
            )
        }

        if executablePath?.lowercased().contains("/.mlx-env/") == true {
            return (
                "位于本机 MLX 虚拟环境中的进程；仅凭可执行文件路径无法确认它正在加载哪个模型。",
                protectionReason == nil
                    ? "结束后，依赖它的本机模型或 Python 任务会停止，正在进行的分析会中断。"
                    : "受保护，不提供结束操作。"
            )
        }

        if protectionReason != nil {
            return (
                "macOS 系统或登录会话进程；未读取命令行参数，具体职责未知。",
                "受保护，不提供结束操作。"
            )
        }
        return (
            "未读取命令行参数，无法确认该进程的具体用途。",
            "结束后依赖它的任务会立即中断；如果用途不明确，建议先不要结束。"
        )
    }

    private static let criticalNames: Set<String> = [
        "kernel_task", "launchd", "loginwindow", "windowserver",
        "runningboardd", "tccd", "cfprefsd", "distnoted",
        "coreservicesd", "pboard", "sharedfilelistd", "usernoted",
        "powerd", "securityd", "trustd", "coreaudiod", "bluetoothd",
        "mds", "mds_stores", "finder", "dock", "systemuiserver",
        "controlcenter", "notificationcenter"
    ]

    private static let protectedPathFragments = [
        "/system/library/coreservices/finder.app/",
        "/system/library/coreservices/dock.app/",
        "/system/library/coreservices/systemuiserver.app/",
        "/system/library/coreservices/controlcenter.app/",
        "/system/library/coreservices/notificationcenter.app/"
    ]

    private static func isCriticalService(name: String, executablePath: String?) -> Bool {
        if criticalNames.contains(name.lowercased()) { return true }
        guard let loweredPath = executablePath?.lowercased() else { return false }
        return protectedPathFragments.contains { loweredPath.contains($0) }
    }

    private static func clampedInt64(_ value: UInt64) -> Int64 {
        value > UInt64(Int64.max) ? Int64.max : Int64(value)
    }
}

/// On-demand stateful sampler that computes native `proc_pid_rusage` CPU% deltas
/// while keeping zero timers or background threads alive when reset/idle.
public actor ProcessAttributionSampler {
    private let inspector: ProcessMemoryInspector
    private var baseline: ProcessMemoryInspector.ProcessSampleBaseline?

    public init(inspector: ProcessMemoryInspector = ProcessMemoryInspector()) {
        self.inspector = inspector
    }

    public func reset() {
        baseline = nil
    }

    public func sample(
        topMemoryLimit: Int = 40,
        topCPULimit: Int = 40,
        warmupMilliseconds: UInt64 = 250
    ) async -> [MemoryProcessSnapshot] {
        if baseline == nil {
            baseline = inspector.captureCPUBaseline()
            if warmupMilliseconds > 0 {
                try? await Task.sleep(nanoseconds: warmupMilliseconds * 1_000_000)
            }
            guard !Task.isCancelled else { return [] }
        } else if let existing = baseline, warmupMilliseconds > 0 {
            let now = DispatchTime.now().uptimeNanoseconds
            let minimumWindowNanoseconds: UInt64 = 60_000_000
            let elapsed = now > existing.capturedUptimeNanoseconds
                ? now - existing.capturedUptimeNanoseconds
                : 0
            if elapsed < minimumWindowNanoseconds {
                try? await Task.sleep(nanoseconds: minimumWindowNanoseconds - elapsed)
                guard !Task.isCancelled else { return [] }
            }
        }
        let result = inspector.sampleProcesses(
            previousBaseline: baseline,
            topMemoryLimit: topMemoryLimit,
            topCPULimit: topCPULimit
        )
        baseline = result.nextBaseline
        return result.processes
    }
}

/// Stabilizes visual row ordering of grouped processes during live polling
/// while the user has expanded a group, is hovering the list, or is confirming
/// termination, keeping live CPU%/memory numbers fresh without cursor-slip.
public enum ProcessGroupOrderStabilizer {
    public struct Result: Equatable, Sendable {
        public let groups: [MemoryApplicationGroup]
        public let groupOrder: [String]
        public let processOrderByGroup: [String: [String]]

        public init(
            groups: [MemoryApplicationGroup],
            groupOrder: [String],
            processOrderByGroup: [String: [String]]
        ) {
            self.groups = groups
            self.groupOrder = groupOrder
            self.processOrderByGroup = processOrderByGroup
        }
    }

    public static func stabilize(
        liveGroups: [MemoryApplicationGroup],
        pinnedGroupOrder: [String],
        pinnedProcessOrderByGroup: [String: [String]],
        freezeOrder: Bool
    ) -> Result {
        guard freezeOrder, !pinnedGroupOrder.isEmpty else {
            let order = liveGroups.map(\.id)
            let perGroup = Dictionary(
                uniqueKeysWithValues: liveGroups.map { ($0.id, $0.processes.map(\.id)) }
            )
            return Result(
                groups: liveGroups,
                groupOrder: order,
                processOrderByGroup: perGroup
            )
        }

        let liveByID = Dictionary(uniqueKeysWithValues: liveGroups.map { ($0.id, $0) })
        var orderedGroups: [MemoryApplicationGroup] = []
        orderedGroups.reserveCapacity(liveGroups.count)
        var seenGroupIDs = Set<String>()

        func stabilizeGroup(_ group: MemoryApplicationGroup) -> MemoryApplicationGroup {
            guard let pinnedProcessIDs = pinnedProcessOrderByGroup[group.id],
                  !pinnedProcessIDs.isEmpty else {
                return group
            }
            let byID = Dictionary(uniqueKeysWithValues: group.processes.map { ($0.id, $0) })
            var orderedProcesses: [MemoryProcessSnapshot] = []
            orderedProcesses.reserveCapacity(group.processes.count)
            var seenProcessIDs = Set<String>()
            for pidKey in pinnedProcessIDs {
                if let process = byID[pidKey], seenProcessIDs.insert(pidKey).inserted {
                    orderedProcesses.append(process)
                }
            }
            for process in group.processes where seenProcessIDs.insert(process.id).inserted {
                orderedProcesses.append(process)
            }
            return MemoryApplicationGroup(
                id: group.id,
                displayName: group.displayName,
                processes: orderedProcesses,
                physicalFootprintBytes: group.physicalFootprintBytes,
                residentBytes: group.residentBytes,
                cpuPercent: group.cpuPercent
            )
        }

        for groupID in pinnedGroupOrder {
            if let live = liveByID[groupID], seenGroupIDs.insert(groupID).inserted {
                orderedGroups.append(stabilizeGroup(live))
            }
        }
        for group in liveGroups where seenGroupIDs.insert(group.id).inserted {
            orderedGroups.append(stabilizeGroup(group))
        }

        let nextOrder = orderedGroups.map(\.id)
        let nextPerGroup = Dictionary(
            uniqueKeysWithValues: orderedGroups.map { ($0.id, $0.processes.map(\.id)) }
        )
        return Result(
            groups: orderedGroups,
            groupOrder: nextOrder,
            processOrderByGroup: nextPerGroup
        )
    }
}

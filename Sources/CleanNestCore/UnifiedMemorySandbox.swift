import Darwin
import Foundation

/// Mutually exclusive memory attribution buckets for Apple Silicon unified memory.
///
/// The five used buckets always sum to `<= totalPhysicalBytes`; any remaining
/// physical capacity belongs to `.freeAndReclaimable`.
public enum MemorySandboxBucketKind: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case kernelWiredAndCompressed
    case localModelRuntime
    case agentAndMCPStack
    case containersAndVMs
    case generalApps
    case freeAndReclaimable

    public var id: String { rawValue }

    public var isUsedBucket: Bool {
        self != .freeAndReclaimable
    }

    public static var usedCases: [MemorySandboxBucketKind] {
        [
            .kernelWiredAndCompressed,
            .localModelRuntime,
            .agentAndMCPStack,
            .containersAndVMs,
            .generalApps
        ]
    }

    public var displayName: String {
        switch self {
        case .kernelWiredAndCompressed: return "内核与压缩内存"
        case .localModelRuntime: return "本地模型运行时"
        case .agentAndMCPStack: return "Agent 与 MCP 栈"
        case .containersAndVMs: return "容器与虚拟机"
        case .generalApps: return "常规应用"
        case .freeAndReclaimable: return "空闲与可回收缓存"
        }
    }
}

public struct MemorySandboxBucket: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let kind: MemorySandboxBucketKind
    public let bytes: Int64
    public let shareOfTotal: Double
    public let processCount: Int

    public var id: MemorySandboxBucketKind { kind }

    public init(
        kind: MemorySandboxBucketKind,
        bytes: Int64,
        shareOfTotal: Double,
        processCount: Int = 0
    ) {
        self.kind = kind
        self.bytes = max(0, bytes)
        self.shareOfTotal = shareOfTotal.isFinite ? min(1, max(0, shareOfTotal)) : 0
        self.processCount = max(0, processCount)
    }
}

/// Reference Q4 quantized local model memory tiers (weights + KV cache / runtime overhead),
/// measured in binary GiB (1 GiB = 1024^3 bytes).
public enum ModelFitTier: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case q4_3B
    case q4_7B
    case q4_14B
    case q4_32B
    case q4_70B
    case q4_120B

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .q4_3B: return "3B Q4"
        case .q4_7B: return "7B/8B Q4"
        case .q4_14B: return "14B Q4"
        case .q4_32B: return "32B Q4"
        case .q4_70B: return "70B Q4"
        case .q4_120B: return "120B Q4"
        }
    }

    public var estimatedGiB: Double {
        switch self {
        case .q4_3B: return 2.5
        case .q4_7B: return 5.5
        case .q4_14B: return 9.5
        case .q4_32B: return 20.5
        case .q4_70B: return 42.0
        case .q4_120B: return 72.0
        }
    }

    /// Exact binary byte footprint (`estimatedGiB * 1024^3`).
    public var estimatedFootprintBytes: Int64 {
        let halfGiB: Int64 = UnifiedMemorySandboxCalculator.giB / 2
        switch self {
        case .q4_3B: return 5 * halfGiB    // 2.5 GiB
        case .q4_7B: return 11 * halfGiB   // 5.5 GiB
        case .q4_14B: return 19 * halfGiB  // 9.5 GiB
        case .q4_32B: return 41 * halfGiB  // 20.5 GiB
        case .q4_70B: return 84 * halfGiB  // 42.0 GiB
        case .q4_120B: return 144 * halfGiB // 72.0 GiB
        }
    }

    /// Headroom required to load comfortably with KV-cache and runtime cushion.
    public var comfortableThresholdBytes: Int64 {
        let scaled = (Double(estimatedFootprintBytes) * UnifiedMemorySandboxCalculator.comfortableMarginMultiplier)
            .rounded(.up)
        return Int64(scaled)
    }
}

public enum ModelFitVerdict: String, Codable, Equatable, Hashable, Sendable {
    case comfortable
    case tight
    case insufficient

    public var displayName: String {
        switch self {
        case .comfortable: return "可流畅装载"
        case .tight: return "接近临界（可能触发压缩内存）"
        case .insufficient: return "超出安全余量"
        }
    }
}

public struct ModelFitAssessment: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let tier: ModelFitTier
    public let requiredBytes: Int64
    public let currentVerdict: ModelFitVerdict
    public let verdictIfModelsUnloaded: ModelFitVerdict

    public var id: ModelFitTier { tier }

    public init(
        tier: ModelFitTier,
        requiredBytes: Int64? = nil,
        currentVerdict: ModelFitVerdict,
        verdictIfModelsUnloaded: ModelFitVerdict
    ) {
        self.tier = tier
        self.requiredBytes = max(0, requiredBytes ?? tier.estimatedFootprintBytes)
        self.currentVerdict = currentVerdict
        self.verdictIfModelsUnloaded = verdictIfModelsUnloaded
    }

    public func verdict(unloadingCurrentModels: Bool) -> ModelFitVerdict {
        unloadingCurrentModels ? verdictIfModelsUnloaded : currentVerdict
    }
}

public struct HostVMMemoryBreakdown: Equatable, Sendable {
    public let wiredBytes: Int64
    public let compressedBytes: Int64
    public let appMemoryBytes: Int64
    public let cachedFilesBytes: Int64
    public let systemUsedBytes: Int64

    public init(
        wiredBytes: Int64,
        compressedBytes: Int64,
        appMemoryBytes: Int64,
        cachedFilesBytes: Int64,
        systemUsedBytes: Int64
    ) {
        self.wiredBytes = max(0, wiredBytes)
        self.compressedBytes = max(0, compressedBytes)
        self.appMemoryBytes = max(0, appMemoryBytes)
        self.cachedFilesBytes = max(0, cachedFilesBytes)
        self.systemUsedBytes = max(0, systemUsedBytes)
    }
}

public struct MemorySandboxProcessInput: Equatable, Sendable {
    public let pid: Int32
    public let name: String
    public let applicationName: String?
    public let executablePath: String?
    public let physicalFootprintBytes: Int64
    public let wiredBytes: Int64

    public init(
        pid: Int32,
        name: String,
        applicationName: String? = nil,
        executablePath: String? = nil,
        physicalFootprintBytes: Int64,
        wiredBytes: Int64 = 0
    ) {
        self.pid = pid
        self.name = name
        self.applicationName = applicationName
        self.executablePath = executablePath
        self.physicalFootprintBytes = max(0, physicalFootprintBytes)
        self.wiredBytes = max(0, wiredBytes)
    }

    public init(snapshot: MemoryProcessSnapshot) {
        self.init(
            pid: snapshot.pid,
            name: snapshot.name,
            applicationName: snapshot.applicationName,
            executablePath: snapshot.executablePath,
            physicalFootprintBytes: snapshot.physicalFootprintBytes,
            wiredBytes: snapshot.wiredBytes
        )
    }
}

public struct UnifiedMemorySandboxSnapshot: Codable, Equatable, Sendable {
    public let capturedAt: Date
    public let totalPhysicalBytes: Int64
    public let kernelWiredAndCompressedBytes: Int64
    public let wiredBytes: Int64
    public let compressedBytes: Int64
    public let localModelRuntimeBytes: Int64
    public let agentAndMCPBytes: Int64
    public let containersAndVMsBytes: Int64
    public let generalAppsBytes: Int64
    public let freeAndReclaimableBytes: Int64
    public let swapUsedBytes: Int64
    public let swapTotalBytes: Int64
    public let pressureLevel: MemoryPressureLevel
    public let safetyReserveBytes: Int64
    public let safeModelHeadroomBytes: Int64
    public let headroomIfModelsUnloadedBytes: Int64
    public let buckets: [MemorySandboxBucket]
    public let modelFitAssessments: [ModelFitAssessment]
    public let overlapClampedBytes: Int64

    public init(
        capturedAt: Date,
        totalPhysicalBytes: Int64,
        kernelWiredAndCompressedBytes: Int64,
        wiredBytes: Int64,
        compressedBytes: Int64,
        localModelRuntimeBytes: Int64,
        agentAndMCPBytes: Int64,
        containersAndVMsBytes: Int64,
        generalAppsBytes: Int64,
        freeAndReclaimableBytes: Int64,
        swapUsedBytes: Int64,
        swapTotalBytes: Int64,
        pressureLevel: MemoryPressureLevel,
        safetyReserveBytes: Int64,
        safeModelHeadroomBytes: Int64,
        headroomIfModelsUnloadedBytes: Int64,
        buckets: [MemorySandboxBucket],
        modelFitAssessments: [ModelFitAssessment],
        overlapClampedBytes: Int64 = 0
    ) {
        self.capturedAt = capturedAt
        self.totalPhysicalBytes = max(0, totalPhysicalBytes)
        self.kernelWiredAndCompressedBytes = max(0, kernelWiredAndCompressedBytes)
        self.wiredBytes = max(0, wiredBytes)
        self.compressedBytes = max(0, compressedBytes)
        self.localModelRuntimeBytes = max(0, localModelRuntimeBytes)
        self.agentAndMCPBytes = max(0, agentAndMCPBytes)
        self.containersAndVMsBytes = max(0, containersAndVMsBytes)
        self.generalAppsBytes = max(0, generalAppsBytes)
        self.freeAndReclaimableBytes = max(0, freeAndReclaimableBytes)
        self.swapUsedBytes = max(0, swapUsedBytes)
        self.swapTotalBytes = max(0, swapTotalBytes)
        self.pressureLevel = pressureLevel
        self.safetyReserveBytes = max(0, safetyReserveBytes)
        self.safeModelHeadroomBytes = max(0, safeModelHeadroomBytes)
        self.headroomIfModelsUnloadedBytes = max(0, headroomIfModelsUnloadedBytes)
        self.buckets = buckets
        self.modelFitAssessments = modelFitAssessments
        self.overlapClampedBytes = max(0, overlapClampedBytes)
    }

    public var usedBuckets: [MemorySandboxBucket] {
        buckets.filter(\.kind.isUsedBucket)
    }

    public var totalUsedBytes: Int64 {
        UnifiedMemorySandboxCalculator.saturatingSum([
            kernelWiredAndCompressedBytes,
            localModelRuntimeBytes,
            agentAndMCPBytes,
            containersAndVMsBytes,
            generalAppsBytes
        ])
    }

    public var usedPercent: Double {
        guard totalPhysicalBytes > 0 else { return 0 }
        let ratio = (Double(totalUsedBytes) / Double(totalPhysicalBytes)) * 100.0
        guard ratio.isFinite else { return 0 }
        return min(100, max(0, ratio))
    }

    public var highestComfortableTier: ModelFitTier? {
        modelFitAssessments
            .filter { $0.currentVerdict == .comfortable }
            .last?
            .tier
    }

    public var highestComfortableTierIfUnloaded: ModelFitTier? {
        modelFitAssessments
            .filter { $0.verdictIfModelsUnloaded == .comfortable }
            .last?
            .tier
    }

    public func bytes(for kind: MemorySandboxBucketKind) -> Int64 {
        switch kind {
        case .kernelWiredAndCompressed: return kernelWiredAndCompressedBytes
        case .localModelRuntime: return localModelRuntimeBytes
        case .agentAndMCPStack: return agentAndMCPBytes
        case .containersAndVMs: return containersAndVMsBytes
        case .generalApps: return generalAppsBytes
        case .freeAndReclaimable: return freeAndReclaimableBytes
        }
    }

    public func bucket(for kind: MemorySandboxBucketKind) -> MemorySandboxBucket? {
        buckets.first { $0.kind == kind }
    }
}

public enum UnifiedMemorySandboxCalculator {
    public static let giB: Int64 = 1_073_741_824
    public static let minimumSafetyReserveBytes: Int64 = 6 * giB
    public static let safetyReserveRatio: Double = 0.15
    public static let comfortableMarginMultiplier: Double = 1.20

    public static func safetyReserveBytes(forTotalPhysicalBytes totalPhysicalBytes: Int64) -> Int64 {
        let safeTotal = max(0, totalPhysicalBytes)
        guard safeTotal > 0 else { return 0 }
        let proportional = Int64((Double(safeTotal) * safetyReserveRatio).rounded(.down))
        return max(minimumSafetyReserveBytes, proportional)
    }

    public static func verdict(
        for tier: ModelFitTier,
        availableHeadroomBytes: Int64
    ) -> ModelFitVerdict {
        let headroom = max(0, availableHeadroomBytes)
        if headroom >= tier.comfortableThresholdBytes {
            return .comfortable
        }
        if headroom >= tier.estimatedFootprintBytes {
            return .tight
        }
        return .insufficient
    }

    /// Assigns a single process to exactly one user-space bucket.
    ///
    /// Priority guarantees mutual exclusion:
    /// 1. Explicit `localModelPIDs`
    /// 2. Explicit `agentPIDs` (deduplicated against local model PIDs)
    /// 3. Known local model runtimes (`LocalModelPlatformAdapterRegistry` & MLX paths)
    /// 4. Virtualization / container engines (checked before generic agent substrings so Claude VM lands here)
    /// 5. Desktop AI agents, CLI agents, and MCP servers
    /// 6. General user apps
    public static func classifyBucket(
        process: MemorySandboxProcessInput,
        localModelPIDs: Set<Int32> = [],
        agentPIDs: Set<Int32> = []
    ) -> MemorySandboxBucketKind {
        if localModelPIDs.contains(process.pid) {
            return .localModelRuntime
        }
        if agentPIDs.contains(process.pid) {
            return .agentAndMCPStack
        }
        if isLocalModelRuntime(process) {
            return .localModelRuntime
        }
        if isContainerOrVM(process) {
            return .containersAndVMs
        }
        if isAgentOrMCP(process) {
            return .agentAndMCPStack
        }
        return .generalApps
    }

    public static func calculate(
        totalPhysicalBytes: Int64,
        wiredBytes: Int64,
        compressedBytes: Int64,
        processes: [MemorySandboxProcessInput],
        localModelPIDs: Set<Int32> = [],
        agentPIDs: Set<Int32> = [],
        swapUsedBytes: Int64 = 0,
        swapTotalBytes: Int64 = 0,
        pressureLevel: MemoryPressureLevel = .unknown,
        capturedAt: Date = Date(),
        systemUsedBytes: Int64? = nil,
        unattributedAppBytes: Int64 = 0
    ) -> UnifiedMemorySandboxSnapshot {
        let total = max(0, totalPhysicalBytes)
        let rawWired = max(0, wiredBytes)
        let rawCompressed = max(0, compressedBytes)

        // 1. Deduplicate processes by positive PID (skip PID <= 0 such as kernel_task).
        var uniqueByPID: [Int32: MemorySandboxProcessInput] = [:]
        uniqueByPID.reserveCapacity(processes.count)
        for process in processes where process.pid > 0 {
            if let existing = uniqueByPID[process.pid] {
                if process.physicalFootprintBytes > existing.physicalFootprintBytes {
                    uniqueByPID[process.pid] = process
                }
            } else {
                uniqueByPID[process.pid] = process
            }
        }

        // 2. Bucket each unique process into exactly one of the 4 user-space buckets,
        //    and accumulate user-owned wired GPU/locked memory (`ri_wired_size`) so
        //    Apple Silicon unified-memory buffers are not double-counted in kernel wired.
        var rawLocalModel: Int64 = 0
        var rawAgent: Int64 = 0
        var rawContainers: Int64 = 0
        // A compact host-only reading can still distinguish app memory from
        // wired/compressed pages. Never add the aggregate to per-process rows.
        var rawGeneral: Int64 = processes.isEmpty ? max(0, unattributedAppBytes) : 0
        var userWiredTotal: Int64 = 0

        var localModelCount = 0
        var agentCount = 0
        var containerCount = 0
        var generalCount = 0

        for process in uniqueByPID.values {
            let footprint = max(0, process.physicalFootprintBytes)
            let userWired = min(footprint, max(0, process.wiredBytes))
            userWiredTotal = saturatingAdd(userWiredTotal, userWired)
            switch classifyBucket(
                process: process,
                localModelPIDs: localModelPIDs,
                agentPIDs: agentPIDs
            ) {
            case .localModelRuntime:
                rawLocalModel = saturatingAdd(rawLocalModel, footprint)
                localModelCount += 1
            case .agentAndMCPStack:
                rawAgent = saturatingAdd(rawAgent, footprint)
                agentCount += 1
            case .containersAndVMs:
                rawContainers = saturatingAdd(rawContainers, footprint)
                containerCount += 1
            case .generalApps, .kernelWiredAndCompressed, .freeAndReclaimable:
                rawGeneral = saturatingAdd(rawGeneral, footprint)
                generalCount += 1
            }
        }

        // Subtract user-owned wired pages (primarily Metal GPU allocations) from system wired.
        let dedupedWired = rawWired > userWiredTotal ? (rawWired - userWiredTotal) : 0
        var overlapClamped = rawWired - dedupedWired

        // 3. Reconcile kernel + user buckets either against authoritative Activity-Monitor
        //    `systemUsedBytes` or via the standalone clamping path when `systemUsedBytes == nil`.
        let kernelWired: Int64
        let kernelCompressed: Int64
        let kernelTotal: Int64
        let finalLocalModel: Int64
        let finalAgent: Int64
        let finalContainers: Int64
        let finalGeneral: Int64

        let rawProcessTotal = saturatingSum([rawLocalModel, rawAgent, rawContainers, rawGeneral])

        if let sysUsed = systemUsedBytes {
            let authoritativeUsed = min(total, max(0, sysUsed))
            let baseWired = min(authoritativeUsed, dedupedWired)
            let maxUserBudget = max(0, authoritativeUsed - baseWired)

            if rawProcessTotal <= maxUserBudget {
                finalLocalModel = rawLocalModel
                finalAgent = rawAgent
                finalContainers = rawContainers
                finalGeneral = rawGeneral

                let remainingSystem = authoritativeUsed - baseWired - rawProcessTotal
                let naiveSum = saturatingSum([baseWired, rawCompressed, rawProcessTotal])
                if naiveSum > authoritativeUsed {
                    overlapClamped = saturatingAdd(overlapClamped, naiveSum - authoritativeUsed)
                }
                kernelCompressed = min(rawCompressed, remainingSystem)
                kernelWired = baseWired + (remainingSystem - kernelCompressed)
                kernelTotal = baseWired + remainingSystem
            } else {
                overlapClamped = saturatingAdd(
                    overlapClamped,
                    saturatingAdd(rawCompressed, rawProcessTotal - maxUserBudget)
                )
                kernelWired = baseWired
                kernelCompressed = 0
                kernelTotal = baseWired
                let clamped = clampProportionally(
                    [rawLocalModel, rawAgent, rawContainers, rawGeneral],
                    to: maxUserBudget
                )
                finalLocalModel = clamped[0]
                finalAgent = clamped[1]
                finalContainers = clamped[2]
                finalGeneral = clamped[3]
            }
        } else {
            let rawKernelTotal = saturatingAdd(dedupedWired, rawCompressed)
            if rawKernelTotal <= total {
                kernelWired = dedupedWired
                kernelCompressed = rawCompressed
            } else {
                overlapClamped = saturatingAdd(overlapClamped, rawKernelTotal - total)
                let scaled = clampProportionally([dedupedWired, rawCompressed], to: total)
                kernelWired = scaled[0]
                kernelCompressed = scaled[1]
            }
            kernelTotal = saturatingAdd(kernelWired, kernelCompressed)

            let remainingBudget = max(0, total - kernelTotal)
            if rawProcessTotal <= remainingBudget {
                finalLocalModel = rawLocalModel
                finalAgent = rawAgent
                finalContainers = rawContainers
                finalGeneral = rawGeneral
            } else {
                overlapClamped = saturatingAdd(overlapClamped, rawProcessTotal - remainingBudget)
                let clamped = clampProportionally(
                    [rawLocalModel, rawAgent, rawContainers, rawGeneral],
                    to: remainingBudget
                )
                finalLocalModel = clamped[0]
                finalAgent = clamped[1]
                finalContainers = clamped[2]
                finalGeneral = clamped[3]
            }
        }

        let usedTotal = saturatingSum([
            kernelTotal,
            finalLocalModel,
            finalAgent,
            finalContainers,
            finalGeneral
        ])
        let freeAndReclaimable = max(0, total - usedTotal)

        // 5. Compute safety reserve, current safe headroom, and hypothetical headroom if local models unload.
        let reserve = safetyReserveBytes(forTotalPhysicalBytes: total)
        let usedPlusReserve = saturatingAdd(usedTotal, reserve)
        let safeHeadroom = total > usedPlusReserve ? total - usedPlusReserve : 0

        let nonModelUsed = saturatingSum([
            kernelTotal,
            finalAgent,
            finalContainers,
            finalGeneral
        ])
        let nonModelPlusReserve = saturatingAdd(nonModelUsed, reserve)
        let headroomIfUnloaded = total > nonModelPlusReserve ? total - nonModelPlusReserve : 0

        let assessments = ModelFitTier.allCases.map { tier in
            ModelFitAssessment(
                tier: tier,
                currentVerdict: verdict(for: tier, availableHeadroomBytes: safeHeadroom),
                verdictIfModelsUnloaded: verdict(for: tier, availableHeadroomBytes: headroomIfUnloaded)
            )
        }

        func share(_ bytes: Int64) -> Double {
            guard total > 0 else { return 0 }
            let value = Double(bytes) / Double(total)
            return value.isFinite ? min(1, max(0, value)) : 0
        }

        let buckets: [MemorySandboxBucket] = [
            MemorySandboxBucket(
                kind: .kernelWiredAndCompressed,
                bytes: kernelTotal,
                shareOfTotal: share(kernelTotal),
                processCount: 0
            ),
            MemorySandboxBucket(
                kind: .localModelRuntime,
                bytes: finalLocalModel,
                shareOfTotal: share(finalLocalModel),
                processCount: localModelCount
            ),
            MemorySandboxBucket(
                kind: .agentAndMCPStack,
                bytes: finalAgent,
                shareOfTotal: share(finalAgent),
                processCount: agentCount
            ),
            MemorySandboxBucket(
                kind: .containersAndVMs,
                bytes: finalContainers,
                shareOfTotal: share(finalContainers),
                processCount: containerCount
            ),
            MemorySandboxBucket(
                kind: .generalApps,
                bytes: finalGeneral,
                shareOfTotal: share(finalGeneral),
                processCount: generalCount
            ),
            MemorySandboxBucket(
                kind: .freeAndReclaimable,
                bytes: freeAndReclaimable,
                shareOfTotal: share(freeAndReclaimable),
                processCount: 0
            )
        ]

        return UnifiedMemorySandboxSnapshot(
            capturedAt: capturedAt,
            totalPhysicalBytes: total,
            kernelWiredAndCompressedBytes: kernelTotal,
            wiredBytes: kernelWired,
            compressedBytes: kernelCompressed,
            localModelRuntimeBytes: finalLocalModel,
            agentAndMCPBytes: finalAgent,
            containersAndVMsBytes: finalContainers,
            generalAppsBytes: finalGeneral,
            freeAndReclaimableBytes: freeAndReclaimable,
            swapUsedBytes: max(0, swapUsedBytes),
            swapTotalBytes: max(0, swapTotalBytes),
            pressureLevel: pressureLevel,
            safetyReserveBytes: reserve,
            safeModelHeadroomBytes: safeHeadroom,
            headroomIfModelsUnloadedBytes: headroomIfUnloaded,
            buckets: buckets,
            modelFitAssessments: assessments,
            overlapClampedBytes: overlapClamped
        )
    }

    public static func calculate(
        totalPhysicalBytes: Int64,
        wiredBytes: Int64,
        compressedBytes: Int64,
        processSnapshots: [MemoryProcessSnapshot],
        localModelPIDs: Set<Int32> = [],
        agentPIDs: Set<Int32> = [],
        swapUsedBytes: Int64 = 0,
        swapTotalBytes: Int64 = 0,
        pressureLevel: MemoryPressureLevel = .unknown,
        capturedAt: Date = Date(),
        systemUsedBytes: Int64? = nil
    ) -> UnifiedMemorySandboxSnapshot {
        calculate(
            totalPhysicalBytes: totalPhysicalBytes,
            wiredBytes: wiredBytes,
            compressedBytes: compressedBytes,
            processes: processSnapshots.map(MemorySandboxProcessInput.init(snapshot:)),
            localModelPIDs: localModelPIDs,
            agentPIDs: agentPIDs,
            swapUsedBytes: swapUsedBytes,
            swapTotalBytes: swapTotalBytes,
            pressureLevel: pressureLevel,
            capturedAt: capturedAt,
            systemUsedBytes: systemUsedBytes
        )
    }

    /// Captures a live unified memory sandbox snapshot using native Darwin syscalls
    /// (`sysctl("hw.memsize")`, `host_statistics64`, `SystemMemoryProbe`, and
    /// `ProcessMemoryInspector`). Call from a background thread / actor, not `MainActor`.
    public static func sample(
        localModelPIDs: Set<Int32> = [],
        agentPIDs: Set<Int32> = [],
        inspector: ProcessMemoryInspector = ProcessMemoryInspector(),
        capturedAt: Date = Date()
    ) -> UnifiedMemorySandboxSnapshot {
        let totalPhysical = physicalMemoryBytes()
        let vmBreakdown = vmMemoryBreakdown()
        let probe = SystemMemoryProbe.sample()
        let processes = inspector.topProcesses(limit: 4_096)

        return calculate(
            totalPhysicalBytes: totalPhysical,
            wiredBytes: vmBreakdown?.wiredBytes ?? 0,
            compressedBytes: vmBreakdown?.compressedBytes ?? probe.compressedBytes ?? 0,
            processSnapshots: processes,
            localModelPIDs: localModelPIDs,
            agentPIDs: agentPIDs,
            swapUsedBytes: probe.swapUsedBytes ?? 0,
            swapTotalBytes: probe.swapTotalBytes ?? 0,
            pressureLevel: probe.pressureLevel,
            capturedAt: capturedAt,
            systemUsedBytes: vmBreakdown?.systemUsedBytes
        )
    }

    public static func physicalMemoryBytes() -> Int64 {
        var memsize: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        if sysctlbyname("hw.memsize", &memsize, &size, nil, 0) == 0,
           size == MemoryLayout<UInt64>.size,
           memsize > 0 {
            return Int64(clamping: memsize)
        }
        return Int64(clamping: ProcessInfo.processInfo.physicalMemory)
    }

    public static func vmMemoryBreakdown() -> HostVMMemoryBreakdown? {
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
        func scaledBytes(_ pages: UInt64) -> Int64 {
            let (raw, overflow) = pages.multipliedReportingOverflow(by: pageSize)
            return overflow ? Int64.max : Int64(clamping: raw)
        }

        let appPages: UInt64
        if statistics.internal_page_count > statistics.purgeable_count {
            appPages = UInt64(statistics.internal_page_count - statistics.purgeable_count)
        } else if statistics.internal_page_count == 0 && statistics.active_count > 0 {
            appPages = UInt64(statistics.active_count)
        } else {
            appPages = 0
        }

        let wiredBytes = scaledBytes(UInt64(statistics.wire_count))
        let compressedBytes = scaledBytes(UInt64(statistics.compressor_page_count))
        let appMemoryBytes = scaledBytes(appPages)
        let cachedPages = UInt64(statistics.external_page_count) &+ UInt64(statistics.purgeable_count)
        let cachedFilesBytes = scaledBytes(cachedPages)
        let systemUsedBytes = saturatingSum([appMemoryBytes, wiredBytes, compressedBytes])

        return HostVMMemoryBreakdown(
            wiredBytes: wiredBytes,
            compressedBytes: compressedBytes,
            appMemoryBytes: appMemoryBytes,
            cachedFilesBytes: cachedFilesBytes,
            systemUsedBytes: systemUsedBytes
        )
    }

    public static func vmWiredAndCompressedBytes() -> (wiredBytes: Int64, compressedBytes: Int64)? {
        vmMemoryBreakdown().map { ($0.wiredBytes, $0.compressedBytes) }
    }

    // MARK: - Classification Helpers

    private static let localModelExactNames: Set<String> = [
        "ollama",
        "ollama_llama_server",
        "omlx",
        "omlx-server",
        "mlx-serve",
        "mlx_lm.server",
        "mlx-lm-server",
        "llama-server",
        "llama_server",
        "llama-cli",
        "lm-studio",
        "lmstudio"
    ]

    private static let localModelPathFragments: [String] = [
        "/.mlx-env/",
        "/ollama.app/",
        "/lm studio.app/",
        "/omlx.app/"
    ]

    private static let vmExactNames: Set<String> = [
        "com.apple.virtualization.virtualmachine",
        "orbstack",
        "orbstack helper",
        "docker",
        "dockerd",
        "containerd",
        "com.docker.virtualization",
        "com.docker.backend",
        "com.docker.hyperkit",
        "vpnkit",
        "vfkit",
        "limactl",
        "colima",
        "podman",
        "gvproxy",
        "hyperkit",
        "prl_vm_app",
        "vmware-vmx",
        "vboxheadless",
        "virtualboxvm",
        "claude vm",
        "claude-vm"
    ]

    private static let vmPathFragments: [String] = [
        "/orbstack.app/",
        "/docker.app/",
        "/utm.app/",
        "/parallels desktop.app/",
        "/vmware fusion.app/",
        "/virtualbox.app/",
        "virtualization.framework",
        "/claude vm"
    ]

    private static let agentApplicationNames: Set<String> = [
        "claude",
        "codex",
        "cursor",
        "windsurf",
        "antigravity",
        "t3 code",
        "t3code",
        "kiro",
        "trae",
        "cherry studio"
    ]

    private static let agentExactProcessNames: Set<String> = [
        "claude",
        "codex",
        "cursor",
        "windsurf",
        "antigravity",
        "t3code",
        "aider",
        "goose",
        "opencode",
        "cline",
        "pi-agent",
        "cleannestmcp"
    ]

    private static let agentMarkerFragments: [String] = [
        "mcp-server",
        "mcp_server",
        "@modelcontextprotocol",
        "modelcontextprotocol",
        "playwright-mcp",
        "/claude.app/",
        "/codex.app/",
        "/cursor.app/",
        "/windsurf.app/",
        "/antigravity.app/",
        "/t3 code.app/"
    ]

    private static func isLocalModelRuntime(_ process: MemorySandboxProcessInput) -> Bool {
        let lowerName = process.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lowerApp = process.applicationName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let lowerPath = process.executablePath?.lowercased() ?? ""

        if localModelExactNames.contains(lowerName) || lowerName.hasPrefix("ollama_llama") {
            return true
        }
        if lowerApp == "ollama" || lowerApp == "lm studio" || lowerApp == "omlx" {
            return true
        }
        if localModelPathFragments.contains(where: { lowerPath.contains($0) }) {
            return true
        }
        if let path = process.executablePath,
           LocalModelPlatformAdapterRegistry.classify(processText: path) != nil {
            return true
        }
        if LocalModelPlatformAdapterRegistry.classify(processText: process.name) != nil {
            return true
        }
        return false
    }

    private static func isContainerOrVM(_ process: MemorySandboxProcessInput) -> Bool {
        let lowerName = process.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lowerApp = process.applicationName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let lowerPath = process.executablePath?.lowercased() ?? ""

        if vmExactNames.contains(lowerName)
            || lowerName.hasPrefix("qemu")
            || lowerName.hasPrefix("com.docker.")
            || lowerName.contains("virtualization.virtualmachine")
            || lowerName.contains("claude vm")
            || lowerName.contains("claude-vm") {
            return true
        }
        if lowerApp == "orbstack"
            || lowerApp == "docker"
            || lowerApp == "docker desktop"
            || lowerApp == "utm"
            || lowerApp == "parallels desktop"
            || lowerApp == "vmware fusion"
            || lowerApp == "virtualbox" {
            return true
        }
        if vmPathFragments.contains(where: { lowerPath.contains($0) }) {
            return true
        }
        return false
    }

    private static func isAgentOrMCP(_ process: MemorySandboxProcessInput) -> Bool {
        let lowerName = process.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lowerApp = process.applicationName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let lowerPath = process.executablePath?.lowercased() ?? ""

        if !lowerApp.isEmpty, agentApplicationNames.contains(lowerApp) {
            return true
        }
        if agentExactProcessNames.contains(lowerName) {
            return true
        }
        if agentMarkerFragments.contains(where: { lowerName.contains($0) || lowerPath.contains($0) }) {
            return true
        }
        return false
    }

    // MARK: - Overflow-Safe Clamping Math

    static func saturatingAdd(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        let a = max(0, lhs)
        let b = max(0, rhs)
        let (sum, overflow) = a.addingReportingOverflow(b)
        return overflow ? Int64.max : sum
    }

    static func saturatingSum(_ values: [Int64]) -> Int64 {
        values.reduce(0) { saturatingAdd($0, $1) }
    }

    /// Scales non-negative bucket values proportionally into `budget` while
    /// preserving `sum(result) <= budget` and `0 <= result[i] <= values[i]`.
    static func clampProportionally(_ values: [Int64], to budget: Int64) -> [Int64] {
        guard !values.isEmpty else { return [] }
        let safeBudget = max(0, budget)
        guard safeBudget > 0 else { return Array(repeating: 0, count: values.count) }

        let safeValues = values.map { max(0, $0) }
        let total = saturatingSum(safeValues)
        guard total > safeBudget, total > 0 else { return safeValues }

        let scale = Double(safeBudget) / Double(total)
        var floors: [Int64] = []
        var fractions: [(index: Int, fraction: Double)] = []
        floors.reserveCapacity(safeValues.count)
        fractions.reserveCapacity(safeValues.count)

        var assigned: Int64 = 0
        for (index, value) in safeValues.enumerated() {
            let exact = Double(value) * scale
            let floored: Int64
            if exact.isFinite && exact > 0 {
                floored = min(value, Int64(exact.rounded(.down)))
            } else {
                floored = 0
            }
            floors.append(floored)
            assigned = saturatingAdd(assigned, floored)
            let remainder = exact.isFinite ? max(0, exact - Double(floored)) : 0
            fractions.append((index, remainder))
        }

        // Handle rare floating-point overshoot if assigned ever exceeds safeBudget.
        if assigned > safeBudget {
            var excess = assigned - safeBudget
            for index in floors.indices.sorted(by: { floors[$0] > floors[$1] }) where excess > 0 {
                let reduction = min(floors[index], excess)
                floors[index] -= reduction
                excess -= reduction
            }
            return floors
        }

        // Distribute rounding remainder via largest-remainder order without exceeding raw values.
        var remaining = safeBudget - assigned
        if remaining > 0 {
            let ordered = fractions.sorted { lhs, rhs in
                if lhs.fraction == rhs.fraction {
                    return safeValues[lhs.index] > safeValues[rhs.index]
                }
                return lhs.fraction > rhs.fraction
            }
            for entry in ordered where remaining > 0 {
                let headroom = safeValues[entry.index] - floors[entry.index]
                guard headroom > 0 else { continue }
                floors[entry.index] += 1
                remaining -= 1
            }
            for entry in ordered where remaining > 0 {
                let headroom = safeValues[entry.index] - floors[entry.index]
                guard headroom > 0 else { continue }
                let delta = min(headroom, remaining)
                floors[entry.index] += delta
                remaining -= delta
            }
        }
        return floors
    }
}

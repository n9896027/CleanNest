import Darwin
import Foundation

// MARK: - Memory Bandwidth Models

/// Pure value estimate of how much DRAM bandwidth headroom an active local model
/// can theoretically convert into decode throughput (tokens/second).
public struct ModelBandwidthEstimate: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public let modelIdentifier: String
    public let runtimeID: String?
    public let estimatedWeightBytes: Int64
    public let theoreticalPeakTokensPerSecond: Double?
    public let observedBandwidthUtilizationPercent: Double?

    public init(
        id: String? = nil,
        modelIdentifier: String,
        runtimeID: String? = nil,
        estimatedWeightBytes: Int64,
        theoreticalPeakTokensPerSecond: Double?,
        observedBandwidthUtilizationPercent: Double?
    ) {
        self.id = id ?? "\(runtimeID ?? "local"):\(modelIdentifier)"
        self.modelIdentifier = modelIdentifier
        self.runtimeID = runtimeID
        self.estimatedWeightBytes = max(0, estimatedWeightBytes)
        self.theoreticalPeakTokensPerSecond = theoreticalPeakTokensPerSecond.flatMap {
            ($0.isFinite && $0 > 0) ? $0 : nil
        }
        self.observedBandwidthUtilizationPercent = observedBandwidthUtilizationPercent.flatMap {
            $0.isFinite ? min(100, max(0, $0)) : nil
        }
    }
}

/// Read-only snapshot of Apple Silicon unified memory controller DRAM bandwidth.
/// Never synthesizes random or fake bandwidth numbers when hardware counters are absent.
public struct MemoryBandwidthSnapshot: Codable, Equatable, Sendable {
    public let capturedAt: Date
    public let source: String
    public let sampleIntervalSeconds: Double
    public let readGBps: Double
    public let writeGBps: Double
    public let totalGBps: Double
    public let theoreticalPeakGBps: Double?
    public let utilizationPercent: Double?
    public let activeModelEstimates: [ModelBandwidthEstimate]

    public init(
        capturedAt: Date = Date(),
        source: String,
        sampleIntervalSeconds: Double,
        readGBps: Double,
        writeGBps: Double,
        totalGBps: Double,
        theoreticalPeakGBps: Double? = nil,
        utilizationPercent: Double? = nil,
        activeModelEstimates: [ModelBandwidthEstimate] = []
    ) {
        self.capturedAt = capturedAt
        self.source = source
        self.sampleIntervalSeconds = max(0, sampleIntervalSeconds.isFinite ? sampleIntervalSeconds : 0)
        self.readGBps = max(0, readGBps.isFinite ? readGBps : 0)
        self.writeGBps = max(0, writeGBps.isFinite ? writeGBps : 0)
        self.totalGBps = max(0, totalGBps.isFinite ? totalGBps : 0)
        self.theoreticalPeakGBps = theoreticalPeakGBps.flatMap { ($0.isFinite && $0 > 0) ? $0 : nil }
        self.utilizationPercent = utilizationPercent.flatMap { $0.isFinite ? min(100, max(0, $0)) : nil }
        self.activeModelEstimates = activeModelEstimates
    }
}

/// Raw delta sample extracted from memory-controller hardware counters over one interval.
public struct MemoryBandwidthCounterDelta: Equatable, Sendable {
    public let readBytes: UInt64
    public let writeBytes: UInt64
    public let totalBytesOverride: UInt64?
    public let intervalSeconds: Double
    public let source: String

    public init(
        readBytes: UInt64,
        writeBytes: UInt64,
        totalBytesOverride: UInt64? = nil,
        intervalSeconds: Double,
        source: String = "ioreport_amc_delta"
    ) {
        self.readBytes = readBytes
        self.writeBytes = writeBytes
        self.totalBytesOverride = totalBytesOverride
        self.intervalSeconds = intervalSeconds
        self.source = source
    }
}

// MARK: - Pure Bandwidth Calculator

public enum SiliconBandwidthCalculator {
    /// Plausible upper bound (2 TB/s) to reject corrupted or wrapped counter spikes.
    public static let maximumPlausibleGBps: Double = 2_000.0
    public static let bytesPerGigabyteDecimal: Double = 1_000_000_000.0

    /// Computes a fail-closed `MemoryBandwidthSnapshot` from a hardware counter delta.
    /// Returns `nil` when the interval is non-positive or readings are implausible.
    public static func snapshot(
        delta: MemoryBandwidthCounterDelta,
        chipBrand: String? = nil,
        theoreticalPeakGBpsOverride: Double? = nil,
        activeModels: [ActiveLocalModelDescriptor] = [],
        modelWeightBytesByIdentifier: [String: Int64] = [:],
        capturedAt: Date = Date()
    ) -> MemoryBandwidthSnapshot? {
        guard delta.intervalSeconds.isFinite,
              delta.intervalSeconds > 0.001,
              delta.intervalSeconds <= 3_600 else {
            return nil
        }

        let readGBps = (Double(delta.readBytes) / bytesPerGigabyteDecimal) / delta.intervalSeconds
        let writeGBps = (Double(delta.writeBytes) / bytesPerGigabyteDecimal) / delta.intervalSeconds
        let totalGBps: Double
        if let overrideBytes = delta.totalBytesOverride {
            totalGBps = max(
                readGBps + writeGBps,
                (Double(overrideBytes) / bytesPerGigabyteDecimal) / delta.intervalSeconds
            )
        } else {
            totalGBps = readGBps + writeGBps
        }

        guard readGBps.isFinite, writeGBps.isFinite, totalGBps.isFinite,
              readGBps >= 0, writeGBps >= 0, totalGBps >= 0,
              totalGBps <= maximumPlausibleGBps else {
            return nil
        }

        let peakGBps = theoreticalPeakGBpsOverride
            ?? chipBrand.flatMap { theoreticalPeakBandwidthGBps(forChipBrand: $0) }
        let utilization: Double?
        if let peakGBps, peakGBps > 0 {
            utilization = min(100.0, max(0.0, (totalGBps / peakGBps) * 100.0))
        } else {
            utilization = nil
        }

        let estimates = estimateModelThroughput(
            activeModels: activeModels,
            theoreticalPeakGBps: peakGBps,
            observedTotalGBps: totalGBps,
            modelWeightBytesByIdentifier: modelWeightBytesByIdentifier
        )

        return MemoryBandwidthSnapshot(
            capturedAt: capturedAt,
            source: delta.source,
            sampleIntervalSeconds: delta.intervalSeconds,
            readGBps: readGBps,
            writeGBps: writeGBps,
            totalGBps: totalGBps,
            theoreticalPeakGBps: peakGBps,
            utilizationPercent: utilization,
            activeModelEstimates: estimates
        )
    }

    /// Reference theoretical unified-memory bandwidth ceilings (GB/s) for Apple Silicon families.
    /// Returns `nil` for unknown or non-Apple Silicon processors.
    public static func theoreticalPeakBandwidthGBps(forChipBrand brand: String) -> Double? {
        let normalized = brand.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalized.contains("apple") else { return nil }

        if normalized.contains("m4") {
            if normalized.contains("ultra") { return 819.0 }
            if normalized.contains("max") { return 546.0 }
            if normalized.contains("pro") { return 273.0 }
            return 120.0
        }
        if normalized.contains("m3") {
            if normalized.contains("ultra") { return 800.0 }
            if normalized.contains("max") { return 400.0 }
            if normalized.contains("pro") { return 150.0 }
            return 100.0
        }
        if normalized.contains("m2") {
            if normalized.contains("ultra") { return 800.0 }
            if normalized.contains("max") { return 400.0 }
            if normalized.contains("pro") { return 200.0 }
            return 100.0
        }
        if normalized.contains("m1") {
            if normalized.contains("ultra") { return 800.0 }
            if normalized.contains("max") { return 400.0 }
            if normalized.contains("pro") { return 200.0 }
            return 68.25
        }
        return nil
    }

    /// Estimates theoretical memory-bandwidth-bound decode ceilings for active local models.
    /// During autoregressive decoding, each generated token streams the active model weights
    /// once across DRAM: `ceiling_tok_s ~= (peak_GBps * 0.80) / weight_GB`.
    public static func estimateModelThroughput(
        activeModels: [ActiveLocalModelDescriptor],
        theoreticalPeakGBps: Double?,
        observedTotalGBps: Double? = nil,
        modelWeightBytesByIdentifier: [String: Int64] = [:]
    ) -> [ModelBandwidthEstimate] {
        guard !activeModels.isEmpty else { return [] }
        let usablePeakGBps = theoreticalPeakGBps.flatMap { ($0.isFinite && $0 > 0) ? $0 * 0.80 : nil }
        let observedUtil: Double? = {
            guard let peak = theoreticalPeakGBps, peak > 0,
                  let observed = observedTotalGBps, observed.isFinite, observed >= 0 else {
                return nil
            }
            return min(100.0, max(0.0, (observed / peak) * 100.0))
        }()

        return activeModels.map { descriptor in
            let identifier = descriptor.displayIdentifier
            let explicitBytes = modelWeightBytesByIdentifier[identifier]
                ?? descriptor.modelID.flatMap { modelWeightBytesByIdentifier[$0] }
                ?? descriptor.modelPath.flatMap { modelWeightBytesByIdentifier[$0] }
            let weightBytes = max(
                0,
                explicitBytes ?? estimatedWeightBytes(fromModelIdentifier: identifier)
            )
            let ceiling: Double?
            if let usablePeakGBps, weightBytes > 0 {
                let weightGB = Double(weightBytes) / bytesPerGigabyteDecimal
                ceiling = weightGB > 0 ? (usablePeakGBps / weightGB) : nil
            } else {
                ceiling = nil
            }
            return ModelBandwidthEstimate(
                modelIdentifier: identifier,
                runtimeID: descriptor.runtimeID,
                estimatedWeightBytes: weightBytes,
                theoreticalPeakTokensPerSecond: ceiling,
                observedBandwidthUtilizationPercent: observedUtil
            )
        }
    }

    /// Pure heuristic to infer approximate quantized weight footprint from a model name
    /// (e.g. `qwen2.5-32b-q4`, `llama-3.3-70b-8bit`, `gemma-3-12b-fp16`).
    public static func estimatedWeightBytes(fromModelIdentifier identifier: String) -> Int64 {
        let lower = identifier.lowercased()
        guard let paramBillions = extractParameterBillions(from: lower), paramBillions > 0 else {
            return 0
        }
        let bytesPerParam: Double
        if lower.contains("fp16") || lower.contains("bf16") || lower.contains("f16") || lower.contains("16bit") {
            bytesPerParam = 2.0
        } else if lower.contains("q8") || lower.contains("8bit") || lower.contains("int8") {
            bytesPerParam = 1.08
        } else if lower.contains("q6") || lower.contains("6bit") {
            bytesPerParam = 0.82
        } else if lower.contains("q5") || lower.contains("5bit") {
            bytesPerParam = 0.70
        } else if lower.contains("q3") || lower.contains("3bit") {
            bytesPerParam = 0.44
        } else if lower.contains("q2") || lower.contains("2bit") {
            bytesPerParam = 0.32
        } else {
            // Default to Q4 quantization (~0.56 bytes/param including scales).
            bytesPerParam = 0.56
        }
        let bytes = paramBillions * 1_000_000_000.0 * bytesPerParam
        guard bytes.isFinite, bytes > 0, bytes < Double(Int64.max) else { return 0 }
        return Int64(bytes.rounded())
    }

    private static func extractParameterBillions(from lowerIdentifier: String) -> Double? {
        let pattern = #"(?:^|[^a-z0-9])(\d+(?:\.\d+)?)\s*b(?:[^a-z0-9]|$)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return nil
        }
        let range = NSRange(lowerIdentifier.startIndex..<lowerIdentifier.endIndex, in: lowerIdentifier)
        guard let match = regex.firstMatch(in: lowerIdentifier, options: [], range: range),
              match.numberOfRanges >= 2,
              let numberRange = Range(match.range(at: 1), in: lowerIdentifier),
              let value = Double(lowerIdentifier[numberRange]),
              value >= 0.5, value <= 1_000 else {
            return nil
        }
        return value
    }

    public static func currentChipBrand() -> String? {
        sysctlString("machdep.cpu.brand_string")
    }

    static func sysctlString(_ name: String) -> String? {
        var size: size_t = 0
        guard name.withCString({ sysctlbyname($0, nil, &size, nil, 0) }) == 0,
              size > 1, size <= 256 else {
            return nil
        }
        var buffer = [CChar](repeating: 0, count: size)
        guard name.withCString({ sysctlbyname($0, &buffer, &size, nil, 0) }) == 0 else {
            return nil
        }
        let raw = String(cString: buffer).trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? nil : raw
    }
}

// MARK: - Zero-Privilege Dynamic IOReport DRAM Bandwidth Probe

/// Zero-privilege dynamic bridge to `/usr/lib/libIOReport.dylib` for Apple Silicon
/// memory-controller bandwidth channels (AMC / DCS / PMP).
///
/// Always fails closed to `nil` on Intel hosts, virtualized CI runners without
/// hardware memory-controller counters, or on the first baseline sample before a
/// valid delta interval exists.
public final class SiliconBandwidthProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var opened = false
    private var unavailable = false
    private var handle: UnsafeMutableRawPointer?
    private var channels: CFDictionary?
    private var subscription: UnsafeMutableRawPointer?
    private var previousSample: CFDictionary?
    private var previousTimestamp: CFAbsoluteTime = 0
    private var activeSourceLabel: String = "ioreport_amc_delta"
    private let chipBrandOverride: String?

    #if arch(arm64)
    private typealias CopyChannelsFn = @convention(c) (
        CFString, CFString?, UInt64, UInt64, UInt64
    ) -> Unmanaged<CFDictionary>?
    private typealias CreateSubscriptionFn = @convention(c) (
        UnsafeMutableRawPointer?,
        CFDictionary,
        UnsafeMutablePointer<Unmanaged<CFDictionary>?>,
        UInt64,
        UnsafeMutableRawPointer?
    ) -> UnsafeMutableRawPointer?
    private typealias CreateSamplesFn = @convention(c) (
        UnsafeMutableRawPointer?,
        CFDictionary,
        UnsafeMutableRawPointer?
    ) -> Unmanaged<CFDictionary>?
    private typealias CreateSamplesDeltaFn = @convention(c) (
        CFDictionary, CFDictionary, UnsafeMutableRawPointer?
    ) -> Unmanaged<CFDictionary>?
    private typealias ChannelNameFn = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    private typealias SimpleValueFn = @convention(c) (CFDictionary, Int32) -> Int64
    private typealias StateCountFn = @convention(c) (CFDictionary) -> Int32
    private typealias StateResidencyFn = @convention(c) (CFDictionary, Int32) -> UInt64

    private var copyChannels: CopyChannelsFn?
    private var createSubscription: CreateSubscriptionFn?
    private var createSamples: CreateSamplesFn?
    private var createSamplesDelta: CreateSamplesDeltaFn?
    private var channelName: ChannelNameFn?
    private var simpleValue: SimpleValueFn?
    private var stateCount: StateCountFn?
    private var stateResidency: StateResidencyFn?
    #endif

    public init(chipBrandOverride: String? = nil) {
        self.chipBrandOverride = chipBrandOverride
    }

    deinit {
        previousSample = nil
        channels = nil
        if let subscription {
            Unmanaged<AnyObject>.fromOpaque(subscription).release()
            self.subscription = nil
        }
        if let handle {
            dlclose(handle)
            self.handle = nil
        }
    }

    /// Samples one delta interval of DRAM bandwidth.
    /// Returns `nil` if the host has no supported memory-controller channels or
    /// if this is the initial baseline call.
    public func sampleSnapshot(
        activeModels: [ActiveLocalModelDescriptor] = [],
        modelWeightBytesByIdentifier: [String: Int64] = [:],
        now: Date = Date()
    ) -> MemoryBandwidthSnapshot? {
        #if arch(arm64)
        lock.lock()
        defer { lock.unlock() }

        guard prepareLocked() else { return nil }
        guard let current = absoluteSampleLocked() else { return nil }
        let currentTime = CFAbsoluteTimeGetCurrent()

        guard let previous = previousSample, previousTimestamp > 0 else {
            previousSample = current
            previousTimestamp = currentTime
            return nil
        }

        let elapsed = currentTime - previousTimestamp
        guard let delta = deltaSampleLocked(previous: previous, current: current) else {
            previousSample = current
            previousTimestamp = currentTime
            return nil
        }
        previousSample = current
        previousTimestamp = currentTime

        guard let parsed = extractBandwidthDeltaLocked(from: delta, elapsed: elapsed) else {
            return nil
        }

        let chipBrand = chipBrandOverride ?? SiliconBandwidthCalculator.currentChipBrand()
        return SiliconBandwidthCalculator.snapshot(
            delta: parsed,
            chipBrand: chipBrand,
            activeModels: activeModels,
            modelWeightBytesByIdentifier: modelWeightBytesByIdentifier,
            capturedAt: now
        )
        #else
        return nil
        #endif
    }

    /// Reports whether this host exposes any supported zero-privilege IOReport
    /// memory-controller bandwidth channel group.
    public static func hostExposesBandwidthChannels() -> Bool {
        #if arch(arm64)
        guard let handle = dlopen("/usr/lib/libIOReport.dylib", RTLD_LAZY) else { return false }
        defer { dlclose(handle) }
        guard let rawSym = dlsym(handle, "IOReportCopyChannelsInGroup") else { return false }
        let copyChannels = unsafeBitCast(rawSym, to: CopyChannelsFn.self)
        for candidate in candidateChannelGroups {
            if let copied = copyChannels(
                candidate.group as CFString,
                candidate.subgroup.map { $0 as CFString },
                0, 0, 0
            )?.takeRetainedValue(),
               let array = ioReportChannelArray(in: copied),
               CFArrayGetCount(array) > 0 {
                return true
            }
        }
        return false
        #else
        return false
        #endif
    }

    #if arch(arm64)
    private struct ChannelGroupSpec {
        let group: String
        let subgroup: String?
        let sourceLabel: String
    }

    private static let candidateChannelGroups: [ChannelGroupSpec] = [
        ChannelGroupSpec(group: "AMC Stats", subgroup: "Perf Counters", sourceLabel: "ioreport_amc_delta"),
        ChannelGroupSpec(group: "AMC Stats", subgroup: nil, sourceLabel: "ioreport_amc_delta"),
        ChannelGroupSpec(group: "DCS", subgroup: nil, sourceLabel: "ioreport_dcs_delta"),
        ChannelGroupSpec(group: "PMP", subgroup: "DRAM", sourceLabel: "ioreport_pmp_delta")
    ]

    private func prepareLocked() -> Bool {
        if unavailable { return false }
        if opened { return channels != nil && subscription != nil }
        opened = true

        guard let handle = dlopen("/usr/lib/libIOReport.dylib", RTLD_LAZY) else {
            unavailable = true
            return false
        }
        self.handle = handle

        guard let copyChannels: CopyChannelsFn = symbolLocked("IOReportCopyChannelsInGroup"),
              let createSubscription: CreateSubscriptionFn = symbolLocked("IOReportCreateSubscription"),
              let createSamples: CreateSamplesFn = symbolLocked("IOReportCreateSamples"),
              let createSamplesDelta: CreateSamplesDeltaFn = symbolLocked("IOReportCreateSamplesDelta"),
              let channelName: ChannelNameFn = symbolLocked("IOReportChannelGetChannelName") else {
            unavailable = true
            return false
        }

        self.copyChannels = copyChannels
        self.createSubscription = createSubscription
        self.createSamples = createSamples
        self.createSamplesDelta = createSamplesDelta
        self.channelName = channelName
        self.simpleValue = symbolLocked("IOReportSimpleGetIntegerValue")
        self.stateCount = symbolLocked("IOReportStateGetCount")
        self.stateResidency = symbolLocked("IOReportStateGetResidency")

        for candidate in Self.candidateChannelGroups {
            guard let copied = copyChannels(
                candidate.group as CFString,
                candidate.subgroup.map { $0 as CFString },
                0, 0, 0
            )?.takeRetainedValue() else {
                continue
            }
            guard let channelList = Self.ioReportChannelArray(in: copied),
                  CFArrayGetCount(channelList) > 0 else {
                continue
            }
            var subscribedOut: Unmanaged<CFDictionary>?
            let created = createSubscription(nil, copied, &subscribedOut, 0, nil)
            let subbed = subscribedOut?.takeRetainedValue()
            if let created, let subbed {
                self.subscription = created
                self.channels = subbed
                self.activeSourceLabel = candidate.sourceLabel
                malloc_zone_pressure_relief(nil, 0)
                return true
            }
            if let created {
                Unmanaged<AnyObject>.fromOpaque(created).release()
            }
        }

        unavailable = true
        return false
    }

    private func symbolLocked<T>(_ name: String) -> T? {
        guard let handle, let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }

    private func absoluteSampleLocked() -> CFDictionary? {
        guard let createSamples, let subscription, let channels else { return nil }
        return createSamples(subscription, channels, nil)?.takeRetainedValue()
    }

    private func deltaSampleLocked(previous: CFDictionary, current: CFDictionary) -> CFDictionary? {
        guard let createSamplesDelta else { return nil }
        return createSamplesDelta(previous, current, nil)?.takeRetainedValue()
    }

    private func extractBandwidthDeltaLocked(
        from delta: CFDictionary,
        elapsed: Double
    ) -> MemoryBandwidthCounterDelta? {
        guard elapsed.isFinite, elapsed > 0.001,
              let channelName,
              let array = Self.ioReportChannelArray(in: delta) else {
            return nil
        }

        let count = CFArrayGetCount(array)
        guard count > 0, count < 512 else { return nil }

        var readBytes: UInt64 = 0
        var writeBytes: UInt64 = 0
        var totalBytes: UInt64 = 0
        var matchedAnyChannel = false

        for index in 0..<count {
            guard let ptr = CFArrayGetValueAtIndex(array, index),
                  Self.coreFoundationTypeID(ptr) == CFDictionaryGetTypeID() else {
                continue
            }
            let channel = Unmanaged<CFDictionary>.fromOpaque(ptr).takeUnretainedValue()
            guard let nameRef = channelName(channel)?.takeUnretainedValue() else { continue }
            let name = (nameRef as String).uppercased()

            // Look for explicit read/write/total DRAM byte/beat counters.
            let isRead = name.contains("RD") || name.contains("READ")
            let isWrite = name.contains("WR") || name.contains("WRITE")
            let isBandwidthMetric = name.contains("DCS") || name.contains("AMC")
                || name.contains("DRAM") || name.contains("MEM") || name.contains("BW")
            guard isBandwidthMetric && (isRead || isWrite || name.contains("TOTAL")) else {
                continue
            }

            guard let rawValue = counterValueLocked(from: channel), rawValue > 0 else { continue }
            matchedAnyChannel = true
            // AMC/DCS burst counters are commonly reported in 64-byte cache-line beats or bytes.
            let multiplier: UInt64 = name.contains("BYTE") ? 1 : 64
            let scaled = rawValue.multipliedReportingOverflow(by: multiplier)
            guard !scaled.overflow else { return nil }

            if isRead && !isWrite {
                let sum = readBytes.addingReportingOverflow(scaled.partialValue)
                guard !sum.overflow else { return nil }
                readBytes = sum.partialValue
            } else if isWrite && !isRead {
                let sum = writeBytes.addingReportingOverflow(scaled.partialValue)
                guard !sum.overflow else { return nil }
                writeBytes = sum.partialValue
            } else {
                let sum = totalBytes.addingReportingOverflow(scaled.partialValue)
                guard !sum.overflow else { return nil }
                totalBytes = sum.partialValue
            }
        }

        guard matchedAnyChannel else { return nil }
        return MemoryBandwidthCounterDelta(
            readBytes: readBytes,
            writeBytes: writeBytes,
            totalBytesOverride: totalBytes > 0 ? totalBytes : nil,
            intervalSeconds: elapsed,
            source: activeSourceLabel
        )
    }

    private func counterValueLocked(from channel: CFDictionary) -> UInt64? {
        if let simpleValue {
            let value = simpleValue(channel, 0)
            if value > 0 {
                return UInt64(value)
            }
        }
        if let stateCount, let stateResidency {
            let states = Int(stateCount(channel))
            if states > 0, states < 64 {
                var sum: UInt64 = 0
                for idx in 0..<states {
                    let res = stateResidency(channel, Int32(idx))
                    let added = sum.addingReportingOverflow(res)
                    guard !added.overflow else { return nil }
                    sum = added.partialValue
                }
                if sum > 0 { return sum }
            }
        }
        return nil
    }

    private static func ioReportChannelArray(in dictionary: CFDictionary) -> CFArray? {
        let key = "IOReportChannels" as CFString
        return withExtendedLifetime(key) { key in
            guard let raw = CFDictionaryGetValue(
                dictionary,
                Unmanaged.passUnretained(key).toOpaque()
            ) else {
                return nil
            }
            guard coreFoundationTypeID(raw) == CFArrayGetTypeID() else { return nil }
            return Unmanaged<CFArray>.fromOpaque(raw).takeUnretainedValue()
        }
    }

    private static func coreFoundationTypeID(_ pointer: UnsafeRawPointer) -> CFTypeID {
        CFGetTypeID(Unmanaged<AnyObject>.fromOpaque(pointer).takeUnretainedValue())
    }
    #endif
}

// MARK: - Kernel Wired VRAM Read-Only Guardrail

public enum WiredVRAMGuardRiskLevel: String, Codable, Equatable, Sendable {
    case systemDefault
    case safe
    case elevated
    case criticalBrickRisk
}

/// Pure read-only guardrail evaluating `iogpu.wired_limit_mb` against total physical memory.
/// Always enforces reserving at least `max(6 GiB, 15% of total physical memory)` for the
/// macOS kernel and WindowServer so users never soft-brick or deadlock their Mac.
public struct WiredVRAMGuardRecommendation: Codable, Equatable, Sendable {
    public let totalPhysicalBytes: Int64
    public let currentLimitMB: Int64?
    public let isSystemDefaultDynamicPool: Bool
    public let minimumKernelReserveBytes: Int64
    public let maximumSafeWiredLimitMB: Int64
    public let recommendedWiredLimitMB: Int64
    public let riskLevel: WiredVRAMGuardRiskLevel
    public let riskSummary: String
    public let applyRecommendedCommand: String
    public let resetToDefaultCommand: String

    public init(
        totalPhysicalBytes: Int64,
        currentLimitMB: Int64?,
        isSystemDefaultDynamicPool: Bool,
        minimumKernelReserveBytes: Int64,
        maximumSafeWiredLimitMB: Int64,
        recommendedWiredLimitMB: Int64,
        riskLevel: WiredVRAMGuardRiskLevel,
        riskSummary: String,
        applyRecommendedCommand: String,
        resetToDefaultCommand: String
    ) {
        self.totalPhysicalBytes = max(0, totalPhysicalBytes)
        self.currentLimitMB = currentLimitMB
        self.isSystemDefaultDynamicPool = isSystemDefaultDynamicPool
        self.minimumKernelReserveBytes = max(0, minimumKernelReserveBytes)
        self.maximumSafeWiredLimitMB = max(0, maximumSafeWiredLimitMB)
        self.recommendedWiredLimitMB = max(0, recommendedWiredLimitMB)
        self.riskLevel = riskLevel
        self.riskSummary = riskSummary
        self.applyRecommendedCommand = applyRecommendedCommand
        self.resetToDefaultCommand = resetToDefaultCommand
    }
}

public enum WiredVRAMGuardProbe {
    public static let sysctlKey = "iogpu.wired_limit_mb"
    public static let miB: Int64 = 1_048_576
    public static let giB: Int64 = 1_073_741_824
    public static let minimumAbsoluteKernelReserveBytes: Int64 = 6 * giB
    public static let minimumKernelReserveRatio: Double = 0.15
    public static let conservativeRecommendedReserveBytes: Int64 = 8 * giB
    public static let conservativeRecommendedReserveRatio: Double = 0.20

    /// Reads `iogpu.wired_limit_mb` strictly read-only via `sysctlbyname`.
    /// Returns `nil` when the sysctl does not exist (e.g. Intel or virtualized runners).
    public static func readCurrentWiredLimitMB() -> Int64? {
        var size: size_t = 0
        guard sysctlKey.withCString({ sysctlbyname($0, nil, &size, nil, 0) }) == 0,
              size > 0 else {
            return nil
        }
        if size == MemoryLayout<Int64>.size {
            var value: Int64 = 0
            guard sysctlKey.withCString({ sysctlbyname($0, &value, &size, nil, 0) }) == 0 else {
                return nil
            }
            return value
        }
        if size == MemoryLayout<Int32>.size {
            var value: Int32 = 0
            guard sysctlKey.withCString({ sysctlbyname($0, &value, &size, nil, 0) }) == 0 else {
                return nil
            }
            return Int64(value)
        }
        return nil
    }

    /// Pure guardrail computation. Never invokes `sysctl` or mutates kernel state.
    public static func evaluate(
        totalPhysicalBytes: Int64,
        currentWiredLimitMB: Int64?
    ) -> WiredVRAMGuardRecommendation {
        let total = max(0, totalPhysicalBytes)
        let proportionalMinReserve = Int64((Double(total) * minimumKernelReserveRatio).rounded(.down))
        let minimumReserve = total > 0
            ? min(total, max(minimumAbsoluteKernelReserveBytes, proportionalMinReserve))
            : minimumAbsoluteKernelReserveBytes

        let maxSafeBytes = max(0, total - minimumReserve)
        let maxSafeMB = maxSafeBytes / miB

        let proportionalRecommendedReserve = Int64(
            (Double(total) * conservativeRecommendedReserveRatio).rounded(.down)
        )
        let conservativeReserve = total > 0
            ? min(total, max(conservativeRecommendedReserveBytes, proportionalRecommendedReserve))
            : conservativeRecommendedReserveBytes
        let recommendedMB = min(maxSafeMB, max(0, total - conservativeReserve) / miB)

        let normalizedCurrent: Int64?
        let isSystemDefault: Bool
        if let raw = currentWiredLimitMB, raw > 0 {
            normalizedCurrent = raw
            isSystemDefault = false
        } else {
            normalizedCurrent = nil
            isSystemDefault = true
        }

        let riskLevel: WiredVRAMGuardRiskLevel
        let summary: String
        if isSystemDefault {
            riskLevel = .systemDefault
            summary = CoreText.format("当前使用 macOS 默认动态 Wired VRAM 池（iogpu.wired_limit_mb=0）；如需为大模型提高上限，安全推荐值不超过 %@ MB，硬防砖上限为 %@ MB。", "\(recommendedMB)", "\(maxSafeMB)")
        } else if let currentMB = normalizedCurrent {
            if currentMB > maxSafeMB {
                riskLevel = .criticalBrickRisk
                summary = CoreText.format("当前 Wired VRAM 上限 %@ MB 已超出防砖护栏上限 %@ MB（必须至少为内核与 WindowServer 保留 %@），存在严重卡死风险，建议立即下调或还原默认。", "\(currentMB)", "\(maxSafeMB)", "\(CleanNestFormatting.memoryBytes(minimumReserve))")
            } else if currentMB > recommendedMB {
                riskLevel = .elevated
                summary = CoreText.format("当前 Wired VRAM 上限 %@ MB 高于保守推荐值 %@ MB，但仍处于硬防砖上限 %@ MB 内；高负载下请留意内存压缩与交换。", "\(currentMB)", "\(recommendedMB)", "\(maxSafeMB)")
            } else {
                riskLevel = .safe
                summary = CoreText.format("当前 Wired VRAM 上限 %@ MB 位于安全护栏范围内（推荐值 %@ MB，硬上限 %@ MB）。", "\(currentMB)", "\(recommendedMB)", "\(maxSafeMB)")
            }
        } else {
            riskLevel = .systemDefault
            summary = "当前使用 macOS 默认动态 Wired VRAM 池。"
        }

        let applyCommand = recommendedMB > 0
            ? "sudo sysctl \(sysctlKey)=\(recommendedMB)"
            : "sudo sysctl \(sysctlKey)=0"
        let resetCommand = "sudo sysctl \(sysctlKey)=0"

        return WiredVRAMGuardRecommendation(
            totalPhysicalBytes: total,
            currentLimitMB: normalizedCurrent,
            isSystemDefaultDynamicPool: isSystemDefault,
            minimumKernelReserveBytes: minimumReserve,
            maximumSafeWiredLimitMB: maxSafeMB,
            recommendedWiredLimitMB: recommendedMB,
            riskLevel: riskLevel,
            riskSummary: summary,
            applyRecommendedCommand: applyCommand,
            resetToDefaultCommand: resetCommand
        )
    }

    public static func captureLive() -> WiredVRAMGuardRecommendation {
        let totalBytes = Int64(clamping: ProcessInfo.processInfo.physicalMemory)
        let currentMB = readCurrentWiredLimitMB()
        return evaluate(totalPhysicalBytes: totalBytes, currentWiredLimitMB: currentMB)
    }
}

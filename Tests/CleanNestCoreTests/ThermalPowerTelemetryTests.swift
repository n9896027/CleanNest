import Darwin
import Foundation
import XCTest
@testable import CleanNestCore

final class ThermalPowerTelemetryTests: XCTestCase {
    func testSRAMScaleDetectsKilohertzAndRejectsAmbiguousUnits() {
        let kilohertz = Data([
            0x60, 0x90, 0x0F, 0x00, 0x16, 0x03, 0x00, 0x00,
            0x60, 0x6C, 0x15, 0x00, 0x20, 0x03, 0x00, 0x00
        ])
        let table = ClusterFrequencyCalculator.hertzTable(fromSRAM: kilohertz)
        XCTAssertEqual(table, [1_020_000_000, 1_404_000_000])

        let alreadyHertz = Data([
            0x00, 0xE1, 0xF5, 0x05, 0x01, 0x00, 0x00, 0x00,
            0x00, 0xCA, 0x9A, 0x3B, 0x02, 0x00, 0x00, 0x00
        ])
        XCTAssertEqual(
            ClusterFrequencyCalculator.hertzTable(fromSRAM: alreadyHertz),
            [100_000_000, 1_000_000_000]
        )

        let tooSmall = Data([0x10, 0x27, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00])
        XCTAssertNil(ClusterFrequencyCalculator.hertzTable(fromSRAM: tooSmall))
        XCTAssertNil(ClusterFrequencyCalculator.hertzTable(fromSRAM: Data([0x01, 0x02, 0x03])))
    }

    func testTableSelectionFailsClosedOnConflictOrLengthMismatch() {
        let seven = [1.0, 2, 3, 4, 5, 6, 7]
        let sevenCopy = seven
        let otherSeven = [1.0, 2, 3, 4, 5, 6, 8]
        XCTAssertEqual(
            ClusterFrequencyCalculator.selectTable(activeCount: 7, tables: [seven, sevenCopy]),
            seven
        )
        XCTAssertNil(ClusterFrequencyCalculator.selectTable(activeCount: 7, tables: [seven, otherSeven]))
        XCTAssertNil(ClusterFrequencyCalculator.selectTable(activeCount: 3, tables: [seven]))
    }

    func testWeightedFrequencyIgnoresIdleAndFailsWhenTheTableDoesNotMatch() throws {
        let channel = ClusterResidencyChannel(name: "ECPU", states: [
            ClusterResidencyState(name: "", residency: 0),
            ClusterResidencyState(name: "IDLE", residency: 5_000),
            ClusterResidencyState(name: "OFF", residency: 9),
            ClusterResidencyState(name: "V0P1", residency: 1_000),
            ClusterResidencyState(name: "V1P0", residency: 3_000)
        ])
        let tables = [[1_000_000_000.0, 2_000_000_000.0]]
        let snapshot = ClusterFrequencyCalculator.snapshot(
            intervalResidencies: [channel],
            frequencyTablesHertz: tables
        )
        let reading = try XCTUnwrap(snapshot?.clusters.first)
        XCTAssertEqual(reading.role, .efficiency)
        XCTAssertEqual(reading.currentHertz ?? -1, 1_750_000_000, accuracy: 1)
        XCTAssertEqual(reading.maximumHertz, 2_000_000_000)
        XCTAssertEqual(reading.activeStateCount, 2)

        let idleOnly = ClusterResidencyChannel(name: "PCPU", states: [
            ClusterResidencyState(name: "DOWN", residency: 10),
            ClusterResidencyState(name: "V0P0", residency: 0)
        ])
        let idleSnapshot = ClusterFrequencyCalculator.snapshot(
            intervalResidencies: [idleOnly],
            frequencyTablesHertz: [[3_000_000_000]]
        )
        XCTAssertNil(idleSnapshot?.clusters.first?.currentHertz)
        XCTAssertEqual(idleSnapshot?.clusters.first?.maximumHertz, 3_000_000_000)

        XCTAssertNil(ClusterFrequencyCalculator.snapshot(
            intervalResidencies: [channel],
            frequencyTablesHertz: [[1_000_000_000]]
        ))
        XCTAssertNil(ClusterFrequencyCalculator.snapshot(
            intervalResidencies: [],
            frequencyTablesHertz: tables
        ))
    }

    func testSuperClusterIsTheExtraPerformanceComplex() {
        XCTAssertEqual(ClusterFrequencyCalculator.role(forChannelName: "PCPU1"), .performanceSuper)
        XCTAssertFalse(ClusterFrequencyCalculator.isPerformanceClusterChannel("PCPM"))
        XCTAssertFalse(ClusterFrequencyCalculator.isPerformanceClusterChannel("ECPU000"))
    }

    func testPowerFlowKeepsSignAndDoesNotInventMissingReadings() {
        XCTAssertEqual(
            SystemPowerFlowSnapshot.batteryNetWatts(voltageMillivolts: 11_800, amperageMilliamps: -1_850) ?? 0,
            -21.83,
            accuracy: 0.01
        )
        XCTAssertEqual(
            SystemPowerFlowSnapshot.batteryNetWatts(voltageMillivolts: 12_500, amperageMilliamps: 1_200) ?? 0,
            15,
            accuracy: 0.001
        )
        XCTAssertNil(SystemPowerFlowSnapshot.batteryNetWatts(voltageMillivolts: nil, amperageMilliamps: -1_000))
        XCTAssertNil(SystemPowerFlowSnapshot.acceptingSystemLoad(0))
        XCTAssertNil(SystemPowerFlowSnapshot.acceptingSystemLoad(900))
        XCTAssertNil(SystemPowerFlowSnapshot.acceptingAdapterInput(-1))
        XCTAssertEqual(SystemPowerFlowSnapshot.acceptingAdapterInput(0), 0)
        let absent = BatteryLongevitySnapshot(
            availability: .noInternalBattery,
            cycleCount: nil,
            designCapacityMAh: nil,
            maxCapacityMAh: nil,
            healthPercent: nil,
            voltageMillivolts: 12_000,
            amperageMilliamps: -1_000,
            powerWatts: 12,
            isExternalConnected: nil,
            isCharging: nil,
            temperatureCelsius: nil,
            sourceDetail: "desktop"
        )
        XCTAssertNil(SystemPowerFlowSnapshot.batteryNetWatts(from: absent))
        XCTAssertEqual(SystemPowerFlowSnapshot.unavailable.jsonValue, SystemPowerFlowSnapshot(
            systemLoadWatts: nil,
            systemLoadSource: nil,
            adapterInputWatts: nil,
            adapterInputSource: nil,
            batteryNetWatts: nil,
            batteryNetSource: nil,
            adapterConnected: nil
        ).jsonValue)
    }

    func testThrottleAttributionRequiresBothHeatAndLocalInference() {
        let nominal = ThermalThrottleAttribution.make(thermalState: .nominal, activeLocalInferenceCount: 2)
        XCTAssertFalse(nominal.isThrottling)
        XCTAssertFalse(nominal.attributesToLocalInference)

        let hotIdle = ThermalThrottleAttribution.make(thermalState: .serious, activeLocalInferenceCount: 0)
        XCTAssertTrue(hotIdle.isThrottling)
        XCTAssertFalse(hotIdle.attributesToLocalInference)

        let linked = ThermalThrottleAttribution.make(thermalState: .fair, activeLocalInferenceCount: 1)
        XCTAssertTrue(linked.attributesToLocalInference)
        XCTAssertEqual(linked.activeLocalInferenceCount, 1)
    }

    func testSeriesKeepsGapsUnfilledAndStaysUnderTheMemoryCap() {
        XCTAssertLessThan(ThermalTimeSeriesBuffer.storageBytes, ThermalTimeSeriesBuffer.maximumStorageBytes)
        var buffer = ThermalTimeSeriesBuffer()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        buffer.record(ThermalSeriesSample(cpuCelsius: 40, thermalState: .nominal), at: start)
        buffer.record(ThermalSeriesSample(cpuCelsius: 50, thermalState: .fair), at: start.addingTimeInterval(1))
        buffer.record(ThermalSeriesSample(cpuCelsius: 70, gpuCelsius: 60, thermalState: .serious), at: start.addingTimeInterval(30))

        let slice = buffer.slice(window: .oneHour, now: start.addingTimeInterval(40))
        XCTAssertEqual(slice.buckets.count, 2)
        XCTAssertEqual(slice.buckets[0].sampleCount, 2)
        XCTAssertEqual(slice.buckets[0].cpuCelsiusMean ?? -1, 45, accuracy: 0.01)
        XCTAssertEqual(slice.buckets[0].cpuCelsiusPeak ?? -1, 50, accuracy: 0.01)
        XCTAssertEqual(slice.buckets[0].thermalState, .fair)
        XCTAssertNil(slice.buckets[0].gpuCelsiusMean)
        XCTAssertEqual(slice.buckets[1].gpuCelsiusMean ?? -1, 60, accuracy: 0.01)
        XCTAssertEqual(slice.buckets[0].startedAt.timeIntervalSince(slice.buckets[1].startedAt), -30, accuracy: 0.1)

        let narrow = buffer.slice(window: .tenMinutes, now: start.addingTimeInterval(-1))
        XCTAssertTrue(narrow.buckets.isEmpty)

        var capped = ThermalTimeSeriesBuffer()
        for index in 0..<(ThermalTimeSeriesBuffer.capacity + 1) {
            capped.record(
                ThermalSeriesSample(cpuCelsius: Double(index), thermalState: .nominal),
                at: start.addingTimeInterval(Double(index) * 5)
            )
        }
        XCTAssertEqual(capped.occupiedCount, ThermalTimeSeriesBuffer.capacity)
        let full = capped.slice(window: .oneHour, now: start.addingTimeInterval(Double(ThermalTimeSeriesBuffer.capacity) * 5))
        XCTAssertEqual(full.buckets.count, ThermalTimeSeriesBuffer.capacity)
        XCTAssertEqual(full.buckets.first?.cpuCelsiusMean ?? -1, 1, accuracy: 0.01)
    }

    func testSeriesMergesRewoundBucketsAndDropsNonFiniteTimestamps() {
        var buffer = ThermalTimeSeriesBuffer()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        buffer.record(ThermalSeriesSample(cpuCelsius: 40, thermalState: .nominal), at: start)
        buffer.record(ThermalSeriesSample(cpuCelsius: 50, thermalState: .fair), at: start.addingTimeInterval(10))
        buffer.record(ThermalSeriesSample(cpuCelsius: 60, thermalState: .serious), at: start)
        buffer.record(ThermalSeriesSample(cpuCelsius: 90, thermalState: .critical), at: start.addingTimeInterval(-30))
        buffer.record(ThermalSeriesSample(cpuCelsius: 1, thermalState: .nominal), at: Date(timeIntervalSince1970: .nan))
        buffer.record(ThermalSeriesSample(cpuCelsius: 1, thermalState: .nominal), at: Date(timeIntervalSince1970: .infinity))
        buffer.record(ThermalSeriesSample(cpuCelsius: 1, thermalState: .nominal), at: Date(timeIntervalSince1970: -.infinity))

        XCTAssertEqual(buffer.occupiedCount, 2)
        let slice = buffer.slice(window: .oneHour, now: start.addingTimeInterval(20))
        XCTAssertEqual(slice.buckets.count, 2)
        XCTAssertEqual(slice.buckets.map(\.startedAt.timeIntervalSince1970), [1_700_000_000, 1_700_000_010])
        XCTAssertEqual(slice.buckets[0].sampleCount, 2)
        XCTAssertEqual(slice.buckets[0].cpuCelsiusMean ?? -1, 50, accuracy: 0.01)
        XCTAssertEqual(slice.buckets[1].sampleCount, 1)
        XCTAssertEqual(slice.buckets[1].cpuCelsiusMean ?? -1, 50, accuracy: 0.01)
    }

    func testIOReportChannelLookupFailsClosedOnMismatchedTypes() {
        let wrongType = NSDictionary(dictionary: ["IOReportChannels": "not-an-array"]) as CFDictionary
        XCTAssertNil(AppleSiliconClusterFrequencyProbe.ioReportChannelArray(in: wrongType))
        XCTAssertNil(AppleSiliconClusterFrequencyProbe.channelDictionaries(in: wrongType))

        let mismatched = NSDictionary(dictionary: [
            "IOReportChannels": NSArray(array: ["not-a-dictionary"])
        ]) as CFDictionary
        XCTAssertNotNil(AppleSiliconClusterFrequencyProbe.ioReportChannelArray(in: mismatched))
        XCTAssertNil(AppleSiliconClusterFrequencyProbe.channelDictionaries(in: mismatched))

        let empty = NSDictionary(dictionary: ["IOReportChannels": NSArray()]) as CFDictionary
        XCTAssertNil(AppleSiliconClusterFrequencyProbe.channelDictionaries(in: empty))

        let valid = NSDictionary(dictionary: [
            "IOReportChannels": NSArray(array: [NSDictionary(dictionary: ["channel": "ECPU"])])
        ]) as CFDictionary
        XCTAssertEqual(AppleSiliconClusterFrequencyProbe.channelDictionaries(in: valid)?.count, 1)
    }

    func testSubscriptionOutParameterReleasesWhenDiscarded() {
        final class Token {}
        var token: Token? = Token()
        weak var weakToken: Token?
        weakToken = token
        let retained = Unmanaged.passRetained(token!)
        token = nil
        XCTAssertNotNil(weakToken)
        autoreleasepool {
            let taken: Token? = AppleSiliconClusterFrequencyProbe.consumeRetained(retained)
            XCTAssertNotNil(taken)
            XCTAssertTrue(taken === weakToken)
        }
        XCTAssertNil(weakToken)
        let missing: Token? = AppleSiliconClusterFrequencyProbe.consumeRetained(nil)
        XCTAssertNil(missing)

        var dictionary: CFMutableDictionary? = CFDictionaryCreateMutable(kCFAllocatorDefault, 0, nil, nil)
        weak var weakDictionary: CFMutableDictionary?
        weakDictionary = dictionary
        let retainedDictionary = Unmanaged<CFDictionary>.passRetained(dictionary!)
        dictionary = nil
        XCTAssertNotNil(weakDictionary)
        autoreleasepool {
            XCTAssertNotNil(AppleSiliconClusterFrequencyProbe.consumeRetainedSubscription(retainedDictionary))
        }
        XCTAssertNil(weakDictionary)
        XCTAssertNil(AppleSiliconClusterFrequencyProbe.consumeRetainedSubscription(nil))
    }

    func testClusterProbePrepareSampleAndReleaseOwnsNoCoreFoundationObjects() async throws {
        let expectsLiveSubscription = Self.expectsLiveClusterSubscription()
        let baseline = AppleSiliconClusterFrequencyProbe.ownedCoreFoundationObjects
        var sawPreparedOwnership = false
        for _ in 0..<3 {
            var probe: AppleSiliconClusterFrequencyProbe? = AppleSiliconClusterFrequencyProbe()
            XCTAssertNil(probe?.sampleSnapshot())
            try await Task.sleep(nanoseconds: 160_000_000)
            let sample = probe?.sampleSnapshot()
            let whileAlive = AppleSiliconClusterFrequencyProbe.ownedCoreFoundationObjects
            let ownedDelta = whileAlive - baseline
            XCTAssertTrue(
                ownedDelta == 0 || ownedDelta == 2 || ownedDelta == 3,
                "owned CoreFoundation objects drifted by \(ownedDelta)"
            )
            if ownedDelta > 0 {
                sawPreparedOwnership = true
            }
            probe = nil
            XCTAssertEqual(
                AppleSiliconClusterFrequencyProbe.ownedCoreFoundationObjects,
                baseline,
                "CoreFoundation objects remained after the probe left scope"
            )
            if !expectsLiveSubscription {
                XCTAssertNil(sample)
                XCTAssertEqual(ownedDelta, 0)
            }
        }
        if expectsLiveSubscription {
            XCTAssertTrue(sawPreparedOwnership)
        } else {
            XCTAssertFalse(sawPreparedOwnership)
        }
    }

    /// Bare metal Apple Silicon with pmgr tables and CPU Stats channels must subscribe.
    /// A virtualized guest, or a host without those channels, must fail closed instead.
    private static func expectsLiveClusterSubscription() -> Bool {
        if isVirtualizedGuest() { return false }
        return AppleSiliconClusterFrequencyProbe.hostExposesClusterFrequencyChannels()
    }

    private static func isVirtualizedGuest() -> Bool {
        var present: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.hv_vmm_present", &present, &size, nil, 0) == 0 else {
            return false
        }
        return present == 1
    }

    func testLiveClusterProbeIsNilUntilADeltaExists() async throws {
        let probe = AppleSiliconClusterFrequencyProbe()
        XCTAssertNil(probe.sampleSnapshot())
        try await Task.sleep(nanoseconds: 150_000_000)
        guard let snapshot = probe.sampleSnapshot() else { return }
        XCTAssertFalse(snapshot.clusters.isEmpty)
        for cluster in snapshot.clusters {
            XCTAssertGreaterThan(cluster.maximumHertz, 500_000_000)
            XCTAssertLessThan(cluster.maximumHertz, 6_500_000_000)
            if let current = cluster.currentHertz {
                XCTAssertGreaterThan(current, 0)
                XCTAssertLessThanOrEqual(current, cluster.maximumHertz + 1)
            }
        }
    }

    func testExtremeReadingsAndNonzeroBasedDataFailSafely() {
        XCTAssertNil(SystemPowerFlowSnapshot.batteryNetWatts(
            voltageMillivolts: 12_000,
            amperageMilliamps: .min
        ))
        let state = Data([0x60, 0x90, 0x0f, 0, 0, 0, 0, 0])
        var padded = Data([0xff])
        padded.append(state)
        XCTAssertEqual(
            ClusterFrequencyCalculator.hertzTable(fromSRAM: padded.dropFirst()),
            [1_020_000_000]
        )
        var buffer = ThermalTimeSeriesBuffer()
        buffer.record(
            .init(cpuCelsius: 40, thermalState: .nominal),
            at: Date(timeIntervalSince1970: Double(Int64.min))
        )
        XCTAssertEqual(buffer.occupiedCount, 0)

        let channels = NSArray(array: [NSDictionary(dictionary: ["channel": "ECPU"])]) as CFArray
        XCTAssertNil(AppleSiliconClusterFrequencyProbe.residencyDictionary(at: -1, in: channels))
        XCTAssertNil(AppleSiliconClusterFrequencyProbe.residencyDictionary(at: 1, in: channels))
        XCTAssertNotNil(AppleSiliconClusterFrequencyProbe.residencyDictionary(at: 0, in: channels))
    }
}

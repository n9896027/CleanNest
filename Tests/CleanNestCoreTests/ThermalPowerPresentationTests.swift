import XCTest
@testable import CleanNestCore

final class ThermalPowerPresentationTests: XCTestCase {
    func testMotionRunsOnlyWhileTheHostIsVisibleAndMotionIsAllowed() {
        XCTAssertTrue(ThermalMotionPolicy.shouldAnimate(
            windowIsVisible: true,
            occlusionContainsVisible: true,
            reduceMotion: false
        ))
        XCTAssertFalse(ThermalMotionPolicy.shouldAnimate(
            windowIsVisible: false,
            occlusionContainsVisible: true,
            reduceMotion: false
        ))
        XCTAssertFalse(ThermalMotionPolicy.shouldAnimate(
            windowIsVisible: true,
            occlusionContainsVisible: false,
            reduceMotion: false
        ))
        XCTAssertFalse(ThermalMotionPolicy.shouldAnimate(
            windowIsVisible: true,
            occlusionContainsVisible: true,
            reduceMotion: true
        ))
    }

    func testPowerRoutesAndFailClosedWattText() {
        let charging = ThermalPowerPresentation.opticalCore(from: flow(
            system: 28.4, adapter: 46, battery: 12.4, connected: true
        ))
        XCTAssertEqual(charging.route, .charging)
        XCTAssertEqual(ThermalPowerPresentation.wattsNumber(charging.systemWatts), "28.4")
        XCTAssertEqual(ThermalPowerPresentation.signedWattsNumber(charging.batteryNetWatts), "+12.4")
        XCTAssertEqual(charging.illuminatedTickCount, 11)
        XCTAssertEqual(charging.loadFraction, 28.4 / 60, accuracy: 0.0001)

        let discharging = ThermalPowerPresentation.opticalCore(from: flow(
            system: 11.2, adapter: 0, battery: -11.0, connected: false
        ))
        XCTAssertEqual(discharging.route, .discharging)
        XCTAssertEqual(ThermalPowerPresentation.signedWattsNumber(discharging.batteryNetWatts), "-11.0")

        let direct = ThermalPowerPresentation.opticalCore(from: flow(
            system: 16, adapter: 16.4, battery: 0.1, connected: true
        ))
        XCTAssertEqual(direct.route, .adapterSupply)

        let unavailable = ThermalPowerPresentation.opticalCore(from: .unavailable)
        XCTAssertEqual(unavailable.route, .unavailable)
        XCTAssertNil(unavailable.systemWatts)
        XCTAssertNil(ThermalPowerPresentation.wattsNumber(unavailable.systemWatts))
        XCTAssertEqual(unavailable.illuminatedTickCount, 0)
        XCTAssertEqual(ThermalPowerPresentation.ringRevolutionsPerSecond(loadFraction: 0), 0)
        XCTAssertEqual(ThermalPowerPresentation.ringAngleDegrees(at: Date(), loadFraction: 0), -90)

        XCTAssertNil(ThermalPowerPresentation.acceptedSystemWatts(0))
        XCTAssertNil(ThermalPowerPresentation.acceptedSystemWatts(600))
        XCTAssertNil(ThermalPowerPresentation.acceptedSystemWatts(.nan))
        XCTAssertNil(ThermalPowerPresentation.wattsNumber(nil))
    }

    func testFrequencyTextNeverInventsAZeroGigahertzReading() {
        XCTAssertNil(ThermalPowerPresentation.frequencyText(hertz: nil))
        XCTAssertNil(ThermalPowerPresentation.frequencyText(hertz: 0))
        XCTAssertNil(ThermalPowerPresentation.frequencyText(hertz: -1))
        XCTAssertNil(ThermalPowerPresentation.frequencyText(hertz: .nan))
        XCTAssertEqual(ThermalPowerPresentation.frequencyText(hertz: 1_420_000_000), "1.42 GHz")
        XCTAssertEqual(ThermalPowerPresentation.frequencyText(hertz: 860_000_000), "0.86 GHz")
        XCTAssertEqual(ThermalPowerPresentation.frequencyText(hertz: 50_000_000), "50 MHz")
        XCTAssertFalse(
            ["0.00 GHz", "0.00"].contains(ThermalPowerPresentation.frequencyText(hertz: 0) ?? "absent")
        )

        let rows = ThermalPowerPresentation.clusterRows(from: CPUClusterFrequencySnapshot(
            source: "test",
            clusters: [
                CPUClusterFrequencyReading(
                    role: .performance,
                    name: "PCPU",
                    currentHertz: nil,
                    maximumHertz: 4_000_000_000,
                    activeStateCount: 10
                ),
                CPUClusterFrequencyReading(
                    role: .efficiency,
                    name: "ECPU",
                    currentHertz: 1_200_000_000,
                    maximumHertz: 2_400_000_000,
                    activeStateCount: 6
                ),
                CPUClusterFrequencyReading(
                    role: .performanceSuper,
                    name: "PCPU1",
                    currentHertz: 0,
                    maximumHertz: 4_000_000_000,
                    activeStateCount: 4
                )
            ]
        ))
        XCTAssertEqual(rows.map(\.name), ["ECPU"])
        XCTAssertEqual(rows[0].activeFraction, 0.5, accuracy: 0.0001)
        XCTAssertNil(ThermalPowerPresentation.clusterRows(from: nil).first)
    }

    func testAttributionRequiresAnActiveLocalInferenceLoad() {
        let quiet = ThermalPowerPresentation.clusterRows(from: CPUClusterFrequencySnapshot(
            source: "test",
            clusters: [
                CPUClusterFrequencyReading(
                    role: .performance,
                    name: "PCPU",
                    currentHertz: 1_000_000_000,
                    maximumHertz: 4_000_000_000,
                    activeStateCount: 8
                )
            ]
        ))
        let hot = ThermalPowerPresentation.clusterRows(from: CPUClusterFrequencySnapshot(
            source: "test",
            clusters: [
                CPUClusterFrequencyReading(
                    role: .performance,
                    name: "PCPU",
                    currentHertz: 3_600_000_000,
                    maximumHertz: 4_000_000_000,
                    activeStateCount: 8
                )
            ]
        ))
        XCTAssertEqual(
            ThermalPowerPresentation.attributionReason(
                thermalState: .critical,
                clusterRows: hot,
                activeInferenceCount: 0
            ),
            .none
        )
        XCTAssertEqual(
            ThermalPowerPresentation.attributionReason(
                thermalState: .nominal,
                clusterRows: quiet,
                activeInferenceCount: 2
            ),
            .none
        )
        XCTAssertEqual(
            ThermalPowerPresentation.attributionReason(
                thermalState: .fair,
                clusterRows: quiet,
                activeInferenceCount: 1
            ),
            .thermalPressure
        )
        XCTAssertEqual(
            ThermalPowerPresentation.attributionReason(
                thermalState: .nominal,
                clusterRows: hot,
                activeInferenceCount: 1
            ),
            .clusterHighLoad
        )
        XCTAssertEqual(
            ThermalPowerPresentation.attributionReason(
                thermalState: .serious,
                clusterRows: hot,
                activeInferenceCount: 1
            ),
            .thermalPressureAndClusterHighLoad
        )
    }

    func testChartKeepsGapsFanlessMachinesAndSparseSamplesHonest() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var buffer = ThermalTimeSeriesBuffer()
        buffer.record(sample(cpu: 50, gpu: 40, nvme: 36, battery: 30, fan: 1_800), at: now.addingTimeInterval(-30))
        buffer.record(sample(cpu: 51, gpu: 41, nvme: 36, battery: 30, fan: 1_820), at: now.addingTimeInterval(-25))
        buffer.record(sample(cpu: 60, gpu: nil, nvme: 37, battery: 31, fan: 0), at: now.addingTimeInterval(-5))

        let chart = ThermalPowerPresentation.chart(
            slice: buffer.slice(window: .tenMinutes, now: now),
            fanCount: 2,
            now: now
        )
        XCTAssertEqual(chart.coverage, .ready)
        XCTAssertEqual(chart.buckets.count, 3)
        let cpuSegments = Set(chart.points.filter { $0.channel == .cpu }.map(\.segment))
        XCTAssertEqual(cpuSegments, [0, 1])
        XCTAssertEqual(chart.points.filter { $0.channel == .fan }.count, 3)
        XCTAssertTrue(chart.points.contains { $0.channel == .fan && $0.value == 0 })

        var firstOnly = ThermalTimeSeriesBuffer()
        firstOnly.record(sample(cpu: 44, gpu: 40, nvme: 33, battery: 30, fan: 900), at: now.addingTimeInterval(-5))
        let collecting = ThermalPowerPresentation.chart(
            slice: firstOnly.slice(window: .tenMinutes, now: now),
            fanCount: 1,
            now: now
        )
        XCTAssertEqual(collecting.coverage, .collecting)
        XCTAssertEqual(collecting.buckets.count, 1)
        XCTAssertEqual(collecting.points.filter { $0.channel == .cpu }.count, 1)

        let fanless = ThermalPowerPresentation.chart(
            slice: buffer.slice(window: .tenMinutes, now: now),
            fanCount: 0,
            now: now
        )
        XCTAssertEqual(fanless.fan, .fanless)
        XCTAssertTrue(fanless.points.allSatisfy { $0.channel != .fan })

        let empty = ThermalPowerPresentation.chart(
            slice: .empty,
            fanCount: nil,
            now: now
        )
        XCTAssertEqual(empty.coverage, .empty)
        XCTAssertEqual(empty.fan, .unavailable)
        XCTAssertTrue(empty.points.isEmpty)

        var ready = ThermalTimeSeriesBuffer()
        for offset in stride(from: -40.0, through: -5.0, by: 5.0) {
            ready.record(
                sample(cpu: 48, gpu: nil, nvme: 35, battery: 31, fan: nil),
                at: now.addingTimeInterval(offset)
            )
        }
        let degraded = ThermalPowerPresentation.chart(
            slice: ready.slice(window: .tenMinutes, now: now),
            fanCount: nil,
            now: now
        )
        XCTAssertEqual(degraded.coverage, .degraded)
        XCTAssertEqual(degraded.missingChannels, [.gpu])
        XCTAssertEqual(degraded.fan, .unavailable)
        XCTAssertNil(ThermalPowerPresentation.celsiusNumber(0))
        XCTAssertEqual(ThermalPowerPresentation.celsiusNumber(62.26), "62.3")
    }

    func testMenuBarPillOmitsMissingCoreTemperature() {
        let pill = ThermalPowerPresentation.menuBarPill(
            flow: flow(system: 18.6, adapter: nil, battery: nil, connected: nil),
            coreCelsius: nil,
            thermalState: .unknown
        )
        XCTAssertEqual(pill.systemWattsText, "18.6")
        XCTAssertNil(pill.peakCelsiusText)
        XCTAssertEqual(pill.thermalState, .unknown)
    }

    func testRippleStaysFixedWhenAnimationIsOff() {
        let date = Date(timeIntervalSince1970: 10_000)
        XCTAssertEqual(ThermalPowerPresentation.ripplePhase(at: date, animates: false), 0)
        XCTAssertGreaterThan(ThermalPowerPresentation.ripplePhase(at: date, animates: true), 0)
        let moving = ThermalPowerPresentation.ringAngleDegrees(at: date, loadFraction: 1)
        let later = ThermalPowerPresentation.ringAngleDegrees(
            at: date.addingTimeInterval(0.4),
            loadFraction: 1
        )
        XCTAssertNotEqual(moving, later)
    }

    private func flow(
        system: Double?,
        adapter: Double?,
        battery: Double?,
        connected: Bool?
    ) -> SystemPowerFlowSnapshot {
        SystemPowerFlowSnapshot(
            systemLoadWatts: system,
            systemLoadSource: system == nil ? nil : "test",
            adapterInputWatts: adapter,
            adapterInputSource: adapter == nil ? nil : "test",
            batteryNetWatts: battery,
            batteryNetSource: battery == nil ? nil : "test",
            adapterConnected: connected
        )
    }

    private func sample(
        cpu: Double?,
        gpu: Double?,
        nvme: Double?,
        battery: Double?,
        fan: Double?
    ) -> ThermalSeriesSample {
        ThermalSeriesSample(
            cpuCelsius: cpu,
            gpuCelsius: gpu,
            nvmeCelsius: nvme,
            batteryCelsius: battery,
            fanRPM: fan,
            thermalState: .nominal
        )
    }
}

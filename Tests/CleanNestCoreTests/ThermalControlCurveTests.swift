import XCTest
@testable import CleanNestCore

final class ThermalControlCurveTests: XCTestCase {
    func testPresetsStayOrderedAndStrongCoolingRunsAhead() throws {
        let quiet = try XCTUnwrap(ThermalControlCurve.quiet.percent(at: 60))
        let balanced = try XCTUnwrap(ThermalControlCurve.balanced.percent(at: 60))
        let strong = try XCTUnwrap(ThermalControlCurve.strongCooling.percent(at: 60))
        XCTAssertEqual(quiet, 31.25, accuracy: 0.001)
        XCTAssertEqual(balanced, 48, accuracy: 0.001)
        XCTAssertGreaterThan(strong, balanced)
        XCTAssertGreaterThan(balanced, quiet)
        XCTAssertEqual(try XCTUnwrap(ThermalControlCurve.quiet.percent(at: 20)), 20, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(ThermalControlCurve.strongCooling.percent(at: 120)), 100, accuracy: 0.001)
    }

    func testLinearAndSmoothMonotonicInterpolation() throws {
        let points = [
            ThermalCurvePoint(temperatureCelsius: 45, percent: 22),
            ThermalCurvePoint(temperatureCelsius: 60, percent: 32)
        ]
        let linear = try XCTUnwrap(ThermalControlCurve(points: points, interpolation: .linear))
        let smooth = try XCTUnwrap(ThermalControlCurve(points: points, interpolation: .smoothMonotonic))
        XCTAssertEqual(try XCTUnwrap(linear.percent(at: 48.75)), 24.5, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(smooth.percent(at: 48.75)), 23.5625, accuracy: 0.001)
        XCTAssertLessThan(try XCTUnwrap(smooth.percent(at: 48.75)), try XCTUnwrap(linear.percent(at: 48.75)))
    }

    func testCustomCurveRejectsNonMonotonicPointsAndClampsPercent() {
        XCTAssertNil(ThermalControlCurve(points: [
            ThermalCurvePoint(temperatureCelsius: 70, percent: 40),
            ThermalCurvePoint(temperatureCelsius: 60, percent: 50)
        ], interpolation: .linear))
        XCTAssertNil(ThermalControlCurve(points: [
            ThermalCurvePoint(temperatureCelsius: 40, percent: 20)
        ], interpolation: .linear))
        XCTAssertNil(ThermalControlCurve(points: [
            ThermalCurvePoint(temperatureCelsius: 40, percent: .nan),
            ThermalCurvePoint(temperatureCelsius: 50, percent: 30)
        ], interpolation: .linear))
        let clamped = ThermalControlCurve(points: [
            ThermalCurvePoint(temperatureCelsius: 30, percent: -10),
            ThermalCurvePoint(temperatureCelsius: 90, percent: 140)
        ], interpolation: .linear)
        XCTAssertEqual(clamped?.points.first?.percent, 0)
        XCTAssertEqual(clamped?.points.last?.percent, 100)
    }

    func testLinkedFansUseEachHardwareRangeAndNeverStop() throws {
        let fans = [
            ThermalFanHardwareLimit(index: 0, minRPM: 1_200, maxRPM: 5_200),
            ThermalFanHardwareLimit(index: 1, minRPM: 1_500, maxRPM: 6_000)
        ]
        let targets = try XCTUnwrap(ThermalFanSyncMap.linkedTargets(percent: 50, fans: fans))
        XCTAssertEqual(targets.map(\.rpm), [3_200, 3_750])
        let floor = try XCTUnwrap(ThermalFanSyncMap.linkedTargets(percent: 0, fans: fans))
        XCTAssertEqual(floor.map(\.rpm), [1_200, 1_500])
        XCTAssertTrue(floor.allSatisfy { $0.rpm > 0 })
        XCTAssertNil(ThermalFanSyncMap.linkedTargets(percent: 40, fans: [
            ThermalFanHardwareLimit(index: 0, minRPM: 0, maxRPM: 4_000)
        ]))
        XCTAssertNil(ThermalFanHardwareLimit(index: 0, minRPM: 3_000, maxRPM: 2_000).rpm(forPercent: 50))
    }

    func testHeatingRisesQuicklyAndCoolingWaitsForDeadbandAndHold() throws {
        let curve = try XCTUnwrap(ThermalControlCurve(points: [
            ThermalCurvePoint(temperatureCelsius: 50, percent: 20),
            ThermalCurvePoint(temperatureCelsius: 70, percent: 90)
        ], interpolation: .linear))
        var controller = ThermalFanHysteresisController(configuration: ThermalFanHysteresisConfiguration(
            deadbandCelsius: 3.5,
            minimumHold: 12,
            risePercentPerSecond: 40,
            fallPercentPerSecond: 2
        ))
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertEqual(try XCTUnwrap(controller.step(temperatureCelsius: 50, curve: curve, at: start)), 20, accuracy: 0.001)
        XCTAssertEqual(
            try XCTUnwrap(controller.step(temperatureCelsius: 70, curve: curve, at: start.addingTimeInterval(1))),
            60,
            accuracy: 0.001
        )
        XCTAssertEqual(
            try XCTUnwrap(controller.step(temperatureCelsius: 70, curve: curve, at: start.addingTimeInterval(2))),
            90,
            accuracy: 0.001
        )
        XCTAssertEqual(
            try XCTUnwrap(controller.step(temperatureCelsius: 68, curve: curve, at: start.addingTimeInterval(3))),
            90,
            accuracy: 0.001
        )
        XCTAssertEqual(
            try XCTUnwrap(controller.step(temperatureCelsius: 60, curve: curve, at: start.addingTimeInterval(4))),
            90,
            accuracy: 0.001
        )
        XCTAssertEqual(
            try XCTUnwrap(controller.step(temperatureCelsius: 60, curve: curve, at: start.addingTimeInterval(15))),
            90,
            accuracy: 0.001
        )
        XCTAssertEqual(
            try XCTUnwrap(controller.step(temperatureCelsius: 60, curve: curve, at: start.addingTimeInterval(17))),
            86,
            accuracy: 0.001
        )
    }
}

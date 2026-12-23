import Foundation
import XCTest
@testable import CleanNest
@testable import CleanNestCore

final class InstrumentProjectionTests: XCTestCase {
    let camera = InstrumentCamera(center: CGPoint(x: 150, y: 128), scale: 1)
    var scene: InstrumentScene {
        .init(style: .storage, dark: false, readings: (1...4).map { .init(amount: Double($0), finish: .titanium) })
    }
    let size = CGSize(width: 352, height: 344)

    func testInstrumentRestTilt() {
        XCTAssertEqual(camera.tilt, 21)
        XCTAssertTrue((16...26).contains(camera.tilt))
    }

    func testBoundedTiltAndParallax() {
        for angle in [-100.0, 0, 21, 100, .nan, .infinity] {
            let value = InstrumentCamera(center: .zero, scale: 1, tilt: angle, parallax: angle)
            XCTAssertTrue((18...24).contains(value.tilt))
            XCTAssertLessThanOrEqual(abs(value.yaw - camera.yaw), 3)
        }
    }

    func testCenterProjection() {
        XCTAssertEqual(camera.project(.init(0, 0, 0)).point, camera.center)
    }

    func testNearEdgeIsLarger() {
        func width(_ z: Double) -> Double {
            camera.project(.init(20, 0, z)).point.x - camera.project(.init(-20, 0, z)).point.x
        }
        XCTAssertGreaterThan(width(50), width(-50))
    }

    func testHeightProjectsUpwards() {
        XCTAssertLessThan(camera.project(.init(0, 14, 0)).point.y, camera.center.y)
    }

    func testSingularAndNonfiniteInputsStayFinite() {
        for value in [0, Double.nan, .infinity, -.infinity, .greatestFiniteMagnitude, 1350, 9000] {
            let projected = camera.project(.init(value, value, value))
            XCTAssertTrue(projected.depth.isFinite && projected.point.x.isFinite && projected.point.y.isFinite)
        }
    }

    func testEmptyAndInvalidWeights() {
        XCTAssertEqual(InstrumentCamera.normalized([0, .infinity, -2, .nan]), [0, 0, 0, 0])
        XCTAssertEqual(InstrumentCamera.normalized([2, 4, 0]), [0.5, 1, 0])
    }

    func testLeadersUseOnlyOrthogonalSegments() {
        let points = InstrumentCamera.leader(from: .init(x: 130, y: 60), to: .init(x: 245, y: 120))
        XCTAssertEqual(points.first, .init(x: 130, y: 60))
        XCTAssertEqual(points.last, .init(x: 245, y: 120))
        for (a, b) in zip(points, points.dropFirst()) {
            XCTAssertTrue(a.x == b.x || a.y == b.y)
        }
    }

    func testStackPaintsFromBottomToTop() {
        XCTAssertEqual(InstrumentMesh(size: size, scene: scene).plates.map(\.index), [3, 2, 1, 0])
    }

    func testColumnsSortedByBaseDepth() {
        let columns = InstrumentScene(style: .silicon, dark: true, readings: scene.readings.reversed())
        let depths = InstrumentMesh(size: size, scene: columns).plates.map {
            $0.camera.project(.init($0.center.x, 0, 0)).depth
        }
        XCTAssertEqual(depths, depths.sorted())
    }

    func testLiftIsBoundedAndReachesExactEndpoint() {
        var target = scene
        target.selected = 2
        XCTAssertEqual(InstrumentScene.mix(scene, target, 0).lift(2), 0)
        XCTAssertTrue((6...12).contains(InstrumentScene.mix(scene, target, 0.5).lift(2)))
        XCTAssertEqual(InstrumentScene.mix(scene, target, 1), target)
    }

    func testGeometryStaysInsideWideAndNarrowCanvas() {
        for width in [210.0, 264, 352, 460] {
            for style in [InstrumentScene.Style.storage, .relief, .silicon] {
                let active = InstrumentScene(style: style, dark: true, readings: scene.readings, selected: 0, parallax: -3)
                let bounds = CGRect(x: 0, y: 0, width: width, height: 344)
                for plate in InstrumentMesh(size: bounds.size, scene: active).plates {
                    for point in plate.outline() + plate.outline(drop: plate.thickness) {
                        XCTAssertTrue(bounds.contains(point), "\(point), \(style)")
                    }
                }
            }
        }
    }

    func testIdleHasNoFrameDeadline() {
        var state = MotionEnvironment()
        state.visible = true
        state.active = true
        state.inViewport = true
        state.mounted = true
        state.unoccluded = true
        var breaker = MotionCircuitBreaker()
        XCTAssertEqual(breaker.request(.volume, state, changed: false), .static)
        XCTAssertNil(breaker.deadline)
        XCTAssertEqual(breaker.request(.volume, state, changed: true), .burst)
        breaker.record(milliseconds: 2.5)
        XCTAssertTrue(breaker.tripped)
        XCTAssertNil(breaker.deadline)
        XCTAssertEqual(breaker.progress(for: breaker.generation), 1)
    }

    func testStoppedAndLowPowerStatesNeverScheduleAFrame() {
        var state = MotionEnvironment()
        state.visible = true
        state.active = true
        state.inViewport = true
        state.mounted = true
        state.unoccluded = true
        for flag in [\MotionEnvironment.active, \.unoccluded, \.minimized, \.lowPower, \.reduceMotion, \.severeHeat] {
            var gated = state
            gated[keyPath: flag].toggle()
            var breaker = MotionCircuitBreaker()
            XCTAssertNotEqual(breaker.request(.budget, gated, changed: true), .burst)
            XCTAssertNil(breaker.deadline)
        }
    }
}

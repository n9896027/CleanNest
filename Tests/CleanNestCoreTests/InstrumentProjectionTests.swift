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

    func testTopDownScreenOrderingAndRows() {
        let top = camera.project(.init(0, 0, 0)).point
        let bottom = camera.project(.init(0, -10, 0)).point
        XCTAssertGreaterThan(bottom.y, top.y)

        let mesh = InstrumentMesh(size: size, scene: scene)
        let rowZero = mesh.plates.first { $0.index == 0 }!.camera.center.y
        let rowThree = mesh.plates.first { $0.index == 3 }!.camera.center.y
        XCTAssertLessThan(rowZero, rowThree)
    }

    func testPlateAnchorsRunTopToBottomForEveryStage() {
        for style in [InstrumentScene.Style.storage, .silicon, .relief] {
            let active = InstrumentScene(style: style, dark: false,
                                         readings: (1...4).map { .init(amount: Double($0), finish: .titanium) })
            let mesh = InstrumentMesh(size: size, scene: active)
            let first = mesh.plates.first { $0.index == 0 }!
            let last = mesh.plates.first { $0.index == active.labelCount - 1 }!
            XCTAssertLessThan(first.anchor.y, last.anchor.y, "\(style) stage rows must run top to bottom")
        }
    }

    func testPlateAnchorsAvoidUpperSilhouettesAndKeepReadableSpacing() {
        func contains(_ point: CGPoint, _ polygon: [CGPoint]) -> Bool {
            guard polygon.count > 2 else { return false }
            var inside = false
            var previous = polygon[polygon.count - 1]
            for current in polygon {
                let crosses = (current.y > point.y) != (previous.y > point.y)
                if crosses {
                    let edgeX = (previous.x - current.x) * (point.y - current.y) /
                        (previous.y - current.y) + current.x
                    if point.x < edgeX { inside.toggle() }
                }
                previous = current
            }
            return inside
        }

        for style in [InstrumentScene.Style.storage, .silicon, .relief] {
            let active = InstrumentScene(style: style, dark: false,
                                         readings: (1...4).map { .init(amount: Double($0), finish: .titanium) })
            let mesh = InstrumentMesh(size: size, scene: active)
            let byIndex = mesh.plates.sorted { $0.index < $1.index }
            for (index, plate) in byIndex.enumerated() {
                for upper in byIndex.prefix(index) {
                    let silhouette = upper.outline() + upper.outline(drop: upper.thickness).reversed()
                    XCTAssertFalse(contains(plate.anchor, silhouette), "\(style) anchor \(plate.index) intersects upper \(upper.index)")
                }
                if let next = byIndex.dropFirst(index + 1).first {
                    XCTAssertGreaterThanOrEqual(next.anchor.y - plate.anchor.y, 14,
                                                "\(style) anchors need vertical separation")
                }
            }
        }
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
        for style in [InstrumentScene.Style.storage, .silicon, .relief] {
            let active = InstrumentScene(style: style, dark: false, readings: scene.readings)
            XCTAssertEqual(InstrumentMesh(size: size, scene: active).plates.map(\.index), [3, 2, 1, 0])
        }
    }

    func testColumnsKeepDepthStableForHitTesting() {
        let columns = InstrumentScene(style: .silicon, dark: true, readings: scene.readings)
        let mesh = InstrumentMesh(size: size, scene: columns)
        XCTAssertEqual(mesh.plates.map(\.index), [3, 2, 1, 0])
        XCTAssertEqual(Set(mesh.plates.map(\.index)), Set(0..<4))
    }

    func testLiftIsBoundedAndReachesExactEndpoint() {
        var target = scene
        target.selected = 2
        XCTAssertEqual(InstrumentScene.mix(scene, target, 0).lift(2), 0)
        XCTAssertTrue((10...20).contains(InstrumentScene.mix(scene, target, 0.5).lift(2)))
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

    func testCompletedScanHighlightsLargestLayerOnlyDuringTransition() {
        var fresh = scene
        fresh.generation = 2
        let midpoint = InstrumentScene.mix(scene, fresh, 0.5)
        XCTAssertEqual(midpoint.lift(3), 12)
        XCTAssertEqual(midpoint.lift(1), 0)
        XCTAssertEqual(InstrumentScene.mix(scene, fresh, 1), fresh)
    }

    func testSpokenReadingIncludesUnitsAndProtection() {
        let label = InstrumentLabel(title: "Storage", value: "1 GiB", detail: "In-Use",
                                    reading: .init(amount: 1, finish: .bronze), shield: true)
        XCTAssertEqual(label.spoken, "Storage, 1 GiB, In-Use")
        XCTAssertEqual(InstrumentLabel.gib(1_610_612_736), "1.50 GiB")
        XCTAssertEqual(InstrumentLabel.gib(nil), "—")
    }

    func testThermalReadingHasSeparateUnits() {
        let reading = InstrumentLabel.thermal(90, 23.4, 2100)
        XCTAssertTrue(reading.spoken.hasSuffix("90.0 °C, 23.4 W  ·  2100 RPM"))
        XCTAssertEqual(reading.reading.finish, .brick)
    }

    func testMissingSensorsDoNotReportZero() {
        let reading = InstrumentLabel.thermal(nil, .nan, .infinity)
        XCTAssertEqual(reading.value, "—")
        XCTAssertEqual(reading.detail, "—  ·  —")
    }

    @MainActor
    func testEmptyStageHasFourAccessibleDestinations() {
        let rows = StorageWaferStage.rows(nil)
        XCTAssertEqual(Set(rows.map(\.spoken)).count, 4)
        XCTAssertTrue(rows.allSatisfy { $0.value == "—" && !$0.detail.isEmpty })
    }
}

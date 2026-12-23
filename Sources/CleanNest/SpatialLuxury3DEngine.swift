import AppKit
import CleanNestCore
import SwiftUI

/// A right-handed camera looking down on the XZ work plane. All conversions to
/// screen coordinates end here. Text stays in the untransformed SwiftUI layer.
struct InstrumentCamera: Equatable, Sendable {
    struct Point: Equatable, Sendable {
        var x, y, z: Double
        init(_ x: Double, _ y: Double, _ z: Double) {
            self.x = x.isFinite ? x : 0
            self.y = y.isFinite ? y : 0
            self.z = z.isFinite ? z : 0
        }
    }

    struct Projection: Equatable, Sendable {
        let point: CGPoint
        let depth: Double
    }

    let center: CGPoint
    let scale: Double
    let tilt: Double
    let yaw: Double
    private let sinT, cosT, sinY, cosY: Double
    private let focalLength = 1350.0

    init(center: CGPoint, scale: Double, tilt: Double = 21, parallax: Double = 0) {
        self.center = center.x.isFinite && center.y.isFinite ? center : .zero
        self.scale = scale.isFinite ? min(16, max(0, scale)) : 0
        self.tilt = min(24, max(18, tilt.isFinite ? tilt : 21))
        yaw = -21 + min(3, max(-3, parallax.isFinite ? parallax : 0))
        sinT = sin(self.tilt * .pi / 180)
        cosT = cos(self.tilt * .pi / 180)
        sinY = sin(yaw * .pi / 180)
        cosY = cos(yaw * .pi / 180)
    }

    func project(_ v: Point) -> Projection {
        let side = v.x * cosY + v.z * sinY
        let front = v.z * cosY - v.x * sinY
        let depth = front * cosT + v.y * sinT
        let factor = scale * focalLength / max(1, focalLength - depth)
        let x = center.x + side * factor
        let y = center.y + (front * sinT - v.y * cosT) * factor
        guard x.isFinite, y.isFinite, depth.isFinite else { return .init(point: center, depth: 0) }
        return .init(point: CGPoint(x: x, y: y), depth: depth)
    }

    static func leader(from dot: CGPoint, to port: CGPoint, offset: Double = 15) -> [CGPoint] {
        let joint = max(dot.x, port.x - offset)
        return [dot, CGPoint(x: joint, y: dot.y), CGPoint(x: joint, y: port.y), port]
    }

    static func normalized(_ values: [Double]) -> [Double] {
        let safe = values.map { $0.isFinite ? max(0, $0) : 0 }
        let greatest = safe.max() ?? 0
        return safe.map { greatest > 0 ? $0 / greatest : 0 }
    }
}

struct InstrumentScene: Equatable, Sendable {
    enum Style: Equatable, Sendable { case storage, silicon, relief }
    enum Finish: Equatable, Sendable { case titanium, emerald, bronze, brick }
    struct Reading: Equatable, Sendable {
        var amount: Double
        let finish: Finish
        var protectedFraction = 0.0
    }
    let style: Style
    let dark: Bool
    var readings: [Reading]
    var selected: Int?
    var parallax: Double = 0
    var lifts: [Double] = []
    var generation = 0

    func lift(_ index: Int) -> Double {
        lifts.indices.contains(index) ? lifts[index] : (selected == index ? 9 : 0)
    }

    static func mix(_ old: Self, _ new: Self, _ progress: Double) -> Self {
        guard old.readings.count == new.readings.count, old.style == new.style, progress < 1 else { return new }
        let t = MotionCircuitBreaker.damped(progress)
        func blend(_ a: Double, _ b: Double) -> Double { a + (b - a) * t }
        var result = new
        result.lifts = new.readings.indices.map { blend(old.lift($0), new.lift($0)) }
        if new.style == .storage, old.generation != new.generation, new.selected == nil,
           let largest = new.readings.indices.max(by: { new.readings[$0].amount < new.readings[$1].amount }) {
            result.lifts[largest] = max(result.lifts[largest], 8 * sin(.pi * progress))
        }
        result.parallax = blend(old.parallax, new.parallax)
        for i in new.readings.indices {
            result.readings[i].amount = blend(old.readings[i].amount, new.readings[i].amount)
        }
        return result
    }
}

struct InstrumentMesh: Sendable {
    typealias Point = InstrumentCamera.Point

    struct Plate: Sendable {
        let index: Int
        let camera: InstrumentCamera
        let halfWidth, halfDepth, thickness: Double
        let center: Point
        var order: Double { camera.project(center).depth }

        func point(_ x: Double, _ y: Double, _ z: Double) -> CGPoint {
            camera.project(Point(center.x + x, center.y + y, center.z + z)).point
        }

        /// Clockwise screen winding. Corners are rounded on the work plane
        /// before perspective, so near and far radii remain physically related.
        func outline(drop: Double = 0, inset: Double = 0) -> [CGPoint] {
            let w = max(0, halfWidth - inset), d = max(0, halfDepth - inset)
            let radius = min(12, min(w, d) * 0.34)
            return Self.cornerSamples.map { x, z, dx, dz in
                point(x * (w - radius) + radius * dx, -drop, z * (d - radius) + radius * dz)
            }
        }

        private static let cornerSamples: [(Double, Double, Double, Double)] = {
            var samples: [(Double, Double, Double, Double)] = []
            for quadrant in 0..<4 {
                for n in 0...5 {
                    let a = (Double(quadrant) + Double(n) / 5) * .pi / 2
                    samples.append((quadrant == 0 || quadrant == 3 ? 1 : -1,
                                    quadrant < 2 ? 1 : -1, cos(a), sin(a)))
                }
            }
            return samples
        }()

        var anchor: CGPoint { point(halfWidth - 2, -1, -halfDepth + 12) }
    }

    let plates: [Plate]
    let width: Double
    let pitch: Double

    init(size: CGSize, scene: InstrumentScene) {
        let w = size.width.isFinite ? max(0, size.width) : 0
        let h = size.height.isFinite ? max(0, size.height) : 0
        width = w
        let count = min(4, scene.readings.count)
        let rowHeight = max(0, h - 56) / Double(max(1, count))
        pitch = rowHeight
        let scale = max(0.01, min((w - 46) / 285, h / 295, 1.18))
        let amounts = InstrumentCamera.normalized(scene.readings.map(\.amount))
        let origin = w * 0.46
        var objects: [Plate] = []
        for i in 0..<count {
            let lift = scene.lift(i)
            let fraction = amounts[i]
            let column = scene.style != .storage
            let x = column ? (Double(i) - Double(count - 1) / 2) * 61 : 0
            let depth = column ? 46.0 : 56.0
            let thickness = column ? 9 + fraction * 96 : 5 + fraction * 10
            let mid = column ? h * 0.68 : 28 + (Double(i) + 0.5) * rowHeight
            let camera = InstrumentCamera(center: CGPoint(x: origin, y: mid - lift),
                                          scale: scale, tilt: 21, parallax: scene.parallax)
            let position = Point(x, column ? thickness : 0, 0)
            objects.append(Plate(index: i, camera: camera,
                                 halfWidth: column ? 26 : 108 + fraction * 13,
                                 halfDepth: depth, thickness: thickness, center: position))
        }
        // Parallel storage plates are separated in screen space. Paint the
        // lower ones first. For columns, compare camera-space depth at the base.
        plates = objects.sorted { a, b in
            if scene.style == .storage { return a.index > b.index }
            return a.camera.project(Point(a.center.x, 0, 0)).depth < b.camera.project(Point(b.center.x, 0, 0)).depth
        }
    }
}


enum InstrumentOptics {
    typealias Plate = InstrumentMesh.Plate

    static func color(_ rgb: Int, _ opacity: Double = 1) -> CGColor {
        CGColor(srgbRed: Double((rgb >> 16) & 255) / 255,
                green: Double((rgb >> 8) & 255) / 255,
                blue: Double(rgb & 255) / 255, alpha: opacity)
    }

    static func path(_ points: [CGPoint], close: Bool = true) -> CGPath {
        let p = CGMutablePath()
        p.addLines(between: points)
        if close { p.closeSubpath() }
        return p
    }

    private static func stroke(_ c: CGContext, _ line: CGPath, _ ink: CGColor, _ width: Double) {
        c.addPath(line)
        c.setStrokeColor(ink)
        c.setLineWidth(width)
        c.strokePath()
    }

    static func gradient(_ c: CGContext, _ colors: [CGColor], from: CGPoint, to: CGPoint) {
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                        colors: colors as CFArray, locations: nil) else { return }
        c.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private static func finish(_ type: InstrumentScene.Finish, dark: Bool) -> [Int] {
        switch type {
        case .titanium: return dark ? [0x8E7452, 0xD4B483, 0x514537] : [0xC8A97E, 0xE6D5B8, 0x927652]
        case .emerald: return dark ? [0x247967, 0x85C7AB, 0x0E4139] : [0x398C75, 0xA7D5BC, 0x19574B]
        case .bronze: return dark ? [0xBA7B42, 0xF1CA89, 0x633E22] : [0xC18A4E, 0xF0D49B, 0x82552B]
        case .brick: return dark ? [0xA24333, 0xEA9880, 0x6A2E24] : [0xB14F40, 0xF4AB91, 0x7C3428]
        }
    }

    static func render(_ c: CGContext, _ size: CGSize, _ old: InstrumentScene, _ target: InstrumentScene, _ p: Double) {
        guard size.width > 48, size.height > 0 else { return }
        let scene = InstrumentScene.mix(old, target, p)
        let mesh = InstrumentMesh(size: size, scene: scene)
        c.saveGState()
        defer { c.restoreGState() }
        c.setLineJoin(.round)
        c.setLineCap(.round)
        scaleMarks(c, size, scene.dark)
        for plate in mesh.plates {
            let reading = scene.readings[plate.index]
            let metal = finish(reading.finish, dark: scene.dark)
            let inspected = scene.selected == plate.index
            let sweep = inspected || old.generation != target.generation ? p : 1
            draw(c, plate, metal, scene.style, scene.dark, inspected, sweep, reading.protectedFraction)
        }
        if scene.style == .silicon { airflow(c, size, mesh, scene) }
        for plate in mesh.plates {
            let index = plate.index
            let dot = plate.anchor
            let port = CGPoint(x: mesh.width - 1, y: 28 + (Double(index) + 0.5) * mesh.pitch)
            let selected = scene.selected == index
            let ink = color(scene.dark ? 0xF3D69B : 0x634B2C, selected ? 1 : 0.70)
            let line = InstrumentCamera.leader(from: dot, to: port, offset: 10 + 5 * Double(index))
            stroke(c, path(line, close: false), ink, selected ? 1.35 : 0.75)
            c.setFillColor(ink)
            c.fillEllipse(in: CGRect(x: dot.x - 2.5, y: dot.y - 2.5, width: 5, height: 5))
            c.fillEllipse(in: CGRect(x: port.x - 2, y: port.y - 2, width: 4, height: 4))
        }
    }

    private static func draw(
        _ c: CGContext, _ plate: Plate, _ metal: [Int], _ style: InstrumentScene.Style,
        _ dark: Bool, _ selected: Bool, _ sweep: Double, _ shield: Double
    ) {
        let top = plate.outline(), bottom = plate.outline(drop: plate.thickness)
        let face = path(top), box = face.boundingBoxOfPath
        let edge = dark ? 0xF9D9A0 : 0xFFFBEE
        c.saveGState()
        c.setShadow(offset: CGSize(width: 1, height: -5), blur: selected ? 14 : 8,
                    color: color(0x160F05, dark ? 0.70 : 0.23))
        c.addPath(path(bottom))
        c.setFillColor(color(metal[2]))
        c.fillPath()
        c.restoreGState()

        // Only front-facing strips contribute to the side wall. One joined
        // silhouette avoids hairline seams at the rounded corners.
        if let right = top.indices.max(by: { top[$0].x < top[$1].x }),
           let left = top.indices.min(by: { top[$0].x < top[$1].x }), right != left {
            // The visible arc can wrap through the first corner sample.
            let arc = (right...(left < right ? left + top.count : left)).map { $0 % top.count }
            let wall = path(arc.map { top[$0] } + arc.reversed().map { bottom[$0] })
            c.saveGState()
            c.addPath(wall)
            c.clip()
            gradient(c, [color(metal[2]), color(metal[0]), color(metal[2]), color(metal[1]), color(metal[2])],
                     from: CGPoint(x: box.minX, y: 0), to: CGPoint(x: box.maxX, y: 0))
            if style != .storage {
                for n in stride(from: 6.0, to: plate.thickness, by: 8) {
                    stroke(c, path(plate.outline(drop: n)), color(0x150F06, 0.48), 1.2)
                    stroke(c, path(plate.outline(drop: n + 1.4)), color(edge, 0.62), 0.6)
                }
            }
            c.restoreGState()
            stroke(c, wall, color(metal[2], 0.8), 0.6)
        }
        c.saveGState()
        c.addPath(face)
        c.clip()
        let left = CGPoint(x: box.minX, y: box.midY)
        let right = CGPoint(x: box.maxX, y: box.minY)
        gradient(c, [color(metal[0]), color(metal[1]), color(metal[0]), color(metal[1])], from: left, to: right)
        let grain = CGMutablePath()
        for i in stride(from: -56.0, through: 56, by: 3.5) {
            grain.move(to: plate.point(-plate.halfWidth, 0, i))
            grain.addLine(to: plate.point(plate.halfWidth, 0, i))
        }
        stroke(c, grain, color(edge, 0.23), 0.5)
        if shield > 0 {
            let w = plate.halfWidth, d = plate.halfDepth
            let split = w * (1 - 2 * min(1, shield))
            c.addPath(path([plate.point(split, 0, -d), plate.point(w, 0, -d),
                            plate.point(w, 0, d), plate.point(split, 0, d)]))
            c.setFillColor(color(0xA56224, 0.65))
            c.fillPath()
        }
        if style == .silicon {
            let die = path(plate.outline(inset: 8))
            c.setFillColor(color(0x16251E, 0.54))
            c.addPath(die)
            c.fillPath()
            stroke(c, die, color(edge), 0.7)
        }
        if sweep < 1 {
            let x = box.minX - 28 + (box.width + 56) * sweep
            gradient(c, [color(edge, 0), color(edge, 0.65), color(edge, 0)],
                     from: CGPoint(x: x - 22, y: box.midY), to: CGPoint(x: x + 22, y: box.midY - 10))
        }
        c.restoreGState()
        stroke(c, face, color(edge, selected ? 1 : 0.87), 1)
        stroke(c, path(plate.outline(inset: 3)), color(metal[2], 0.54), 0.55)
    }

    private static func scaleMarks(_ c: CGContext, _ size: CGSize, _ dark: Bool) {
        let marks = CGMutablePath()
        for i in 0...32 {
            let y = 14 + (size.height - 28) * Double(i) / 32
            marks.move(to: CGPoint(x: 2, y: y))
            marks.addLine(to: CGPoint(x: i % 4 == 0 ? 11 : 5, y: y))
        }
        stroke(c, marks, color(dark ? 0xDFCCAC : 0x282620, 0.42), 0.65)
    }

    private static func airflow(_ c: CGContext, _ size: CGSize, _ mesh: InstrumentMesh, _ scene: InstrumentScene) {
        guard let first = mesh.plates.first else { return }
        let camera = first.camera
        let heat = scene.readings.last?.finish == .brick
        let ink = heat ? 0xCA5D42 : (scene.dark ? 0x8DE7C1 : 0x176B59)
        for row in 0..<3 {
            let y = 120.0 + 8 * Double(row)
            let plane = CGMutablePath()
            for i in 0...16 {
                let x = -123.0 + Double(i) * 15.5
                let v = camera.project(.init(x, y + 6 * sin(x / 47), 8)).point
                if i == 0 { plane.move(to: v) } else { plane.addLine(to: v) }
            }
            stroke(c, plane, color(ink, 0.82), 1)
            for i in (0...16).reversed() {
                let x = -123.0 + Double(i) * 15.5
                plane.addLine(to: camera.project(.init(x, y + 6 * sin(x / 47), -16)).point)
            }
            plane.closeSubpath()
            c.addPath(plane)
            c.setFillColor(color(ink, 0.11))
            c.fillPath()
        }
    }

    static func rim(_ c: CGContext, _ size: CGSize, dark: Bool, progress: Double) {
        let box = CGRect(origin: .zero, size: size).insetBy(dx: 0.7, dy: 0.7)
        guard box.width > 3, box.height > 3 else { return }
        let r = box.height / 2
        let outer = CGPath(roundedRect: box, cornerWidth: r, cornerHeight: r, transform: nil)
        stroke(c, outer, color(dark ? 0xD4B483 : 0x8E7452, 0.80), 1)
        let inner = CGPath(roundedRect: box.insetBy(dx: 1.5, dy: 1.5),
                           cornerWidth: r - 1.5, cornerHeight: r - 1.5, transform: nil)
        stroke(c, inner, color(0xFFF5E2, dark ? 0.24 : 0.84), 0.65)
        if progress < 1 {
            c.saveGState()
            c.addPath(outer)
            c.setLineWidth(1.3)
            c.replacePathWithStrokedPath()
            c.clip()
            let x = (box.width + 100) * progress - 50
            gradient(c, [color(0xD4B483, 0), color(0xFFF0C5), color(0xD4B483, 0)],
                     from: CGPoint(x: x - 55, y: 0), to: CGPoint(x: x + 55, y: 0))
            c.restoreGState()
        }
    }
}

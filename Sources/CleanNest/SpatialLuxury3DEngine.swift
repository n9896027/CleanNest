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

    static func leader(from dot: CGPoint, to port: CGPoint, offset: Double = 15,
                       jointX: Double? = nil) -> [CGPoint] {
        let requested = jointX ?? (port.x - offset)
        let joint = min(max(requested, min(dot.x, port.x)), max(dot.x, port.x))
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
    let labelCount: Int

    init(style: Style, dark: Bool, readings: [Reading], selected: Int? = nil,
         parallax: Double = 0, lifts: [Double] = [], generation: Int = 0,
         labelCount: Int? = nil) {
        self.style = style
        self.dark = dark
        self.readings = readings
        self.selected = selected
        self.parallax = parallax
        self.lifts = lifts
        self.generation = generation
        self.labelCount = min(readings.count, max(0, labelCount ?? readings.count))
    }

    func lift(_ index: Int) -> Double {
        if lifts.indices.contains(index) { return lifts[index] }
        guard let selected else { return 0 }
        if selected == index { return 20 }
        return abs(selected - index) == 1 ? 6 : 0
    }

    static func mix(_ old: Self, _ new: Self, _ progress: Double) -> Self {
        guard old.readings.count == new.readings.count, old.style == new.style, progress < 1 else { return new }
        let t = MotionCircuitBreaker.damped(progress)
        func blend(_ a: Double, _ b: Double) -> Double { a + (b - a) * t }
        var result = new
        result.lifts = new.readings.indices.map { blend(old.lift($0), new.lift($0)) }
        if new.style == .storage, old.generation != new.generation, new.selected == nil,
           let largest = new.readings.indices.max(by: { new.readings[$0].amount < new.readings[$1].amount }) {
            result.lifts[largest] = max(result.lifts[largest], 12 * sin(.pi * progress))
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

        /// Leader dots sit on the exposed right/front bevel midpoint. Keeping
        /// the dot on the sidewall avoids placing a lower row inside the top
        /// face of the slab above it.
        var anchor: CGPoint { point(halfWidth - 2, -thickness * 0.5, halfDepth * 0.62) }
    }

    let plates: [Plate]
    let width: Double
    let pitch: Double
    let assemblyCenterX: Double

    init(size: CGSize, scene: InstrumentScene) {
        let w = size.width.isFinite ? max(0, size.width) : 0
        let h = size.height.isFinite ? max(0, size.height) : 0
        width = w
        let count = min(4, scene.readings.count)
        let geometryHeight = scene.style == .storage ? max(0, h - 72) : max(0, h - 56)
        let rowHeight = geometryHeight / Double(max(1, count))
        pitch = max(0, h - 56) / Double(max(1, scene.labelCount))
        let scale = max(0.01, min((w - 42) / 250, h / 290, 1.28) * 0.84)
        let amounts = InstrumentCamera.normalized(scene.readings.map(\.amount))
        let origin = w * 0.56
        assemblyCenterX = origin
        var objects: [Plate] = []
        for i in 0..<count {
            let lift = scene.lift(i)
            let fraction = amounts[i]
            let depth: Double
            let thickness: Double
            let mid: Double
            let x: Double
            switch scene.style {
            case .storage:
                x = 0
                depth = 56
                thickness = 5 + fraction * 10
                mid = 24 + (Double(i) + 0.5) * rowHeight
            case .silicon:
                x = (Double(i) - Double(count - 1) / 2) * 3
                depth = 52
                thickness = 13 + fraction * 10
                mid = h * 0.70 - Double(count - 1 - i) * 20
            case .relief:
                x = (Double(i) - Double(count - 1) / 2) * 7
                depth = 48
                thickness = 10 + fraction * 16
                mid = h * 0.73 - Double(count - 1 - i) * 22
            }
            var screenMid = mid
            var xOffset = 0.0
            var depthOffset = 0.0
            if scene.style == .storage, let selected = scene.selected {
                if i < selected { screenMid -= 10 }
                else if i > selected { screenMid += 10 }
                else { xOffset = 8; depthOffset = -8 }
            }
            let camera = InstrumentCamera(center: CGPoint(x: origin + xOffset, y: screenMid - lift),
                                          scale: scale, tilt: 21, parallax: scene.parallax)
            let position = Point(x + xOffset, 0, depthOffset)
            objects.append(Plate(index: i, camera: camera,
                                 halfWidth: scene.style == .storage ? 108 + fraction * 13 : (scene.style == .silicon ? 76 + fraction * 8 : 92 + fraction * 10),
                                 halfDepth: depth, thickness: thickness, center: position))
        }
        // Every stage uses the same screen-row ordering. Paint the lower slabs
        // first so the upper slab's front bevel remains visible.
        plates = objects.sorted { a, b in a.index > b.index }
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
        plinth(c, size, mesh, scene)
        for plate in mesh.plates {
            let reading = scene.readings[plate.index]
            let metal = finish(reading.finish, dark: scene.dark)
            let inspected = scene.selected == plate.index
            let sweep = inspected || old.generation != target.generation ? p : 1
            draw(c, plate, metal, scene.style, scene.dark, inspected, sweep, reading.protectedFraction)
        }
        if scene.style == .silicon { airflow(c, size, mesh, scene) }
        let leaderPlates = mesh.plates.filter { $0.index < scene.labelCount }
        let maxAnchorX = Double(leaderPlates.map(\.anchor.x).max() ?? 0)
        let portX = mesh.width - 1
        let channelStart = maxAnchorX + 12
        let channelEnd = portX - 12
        let channelSpan = max(0, channelEnd - channelStart)
        let channelCount = max(1, leaderPlates.count)
        let channelOrder = leaderPlates.sorted { $0.index < $1.index }
        let channels: [Int: Double] = Dictionary(uniqueKeysWithValues: channelOrder.enumerated().map { offset, plate in
            let fraction = Double(offset + 1) / Double(channelCount + 1)
            return (plate.index, channelStart + channelSpan * fraction)
        })
        for plate in leaderPlates {
            let index = plate.index
            let dot = plate.anchor
            let port = CGPoint(x: portX, y: 28 + (Double(index) + 0.5) * mesh.pitch)
            let selected = scene.selected == index
            let ink = color(scene.dark ? 0xF3D69B : 0x634B2C, selected ? 1 : 0.70)
            let line = InstrumentCamera.leader(from: dot, to: port, jointX: channels[index])
            stroke(c, path(line, close: false), ink, selected ? 1.35 : 0.75)
            c.setFillColor(ink)
            let dotRect = CGRect(x: dot.x - 2.5, y: dot.y - 2.5, width: 5, height: 5)
            c.fillEllipse(in: dotRect)
            c.setStrokeColor(color(scene.dark ? 0x34271A : 0x4B3623, 0.95))
            c.setLineWidth(0.65)
            c.strokeEllipse(in: dotRect)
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
        for i in stride(from: -56.0, through: 56, by: style == .storage ? 5.0 : 9.0) {
            grain.move(to: plate.point(-plate.halfWidth, 0, i))
            grain.addLine(to: plate.point(plate.halfWidth, 0, i))
        }
        stroke(c, grain, color(edge, 0.23), 0.5)
        if style == .storage {
            let grid = CGMutablePath()
            for i in stride(from: -plate.halfWidth + 18, through: plate.halfWidth - 18, by: 22) {
                grid.move(to: plate.point(i, 0.3, -plate.halfDepth + 9))
                grid.addLine(to: plate.point(i, 0.3, plate.halfDepth - 9))
            }
            for i in stride(from: -plate.halfDepth + 10, through: plate.halfDepth - 10, by: 18) {
                grid.move(to: plate.point(-plate.halfWidth + 10, 0.3, i))
                grid.addLine(to: plate.point(plate.halfWidth - 10, 0.3, i))
            }
            stroke(c, grid, color(edge, 0.16), 0.45)
        }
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
            for x in [-plate.halfWidth * 0.42, plate.halfWidth * 0.42] {
                c.setFillColor(color(edge, 0.78))
                c.fillEllipse(in: CGRect(x: plate.point(x, 0.6, -plate.halfDepth * 0.28).x - 1.6,
                                         y: plate.point(x, 0.6, -plate.halfDepth * 0.28).y - 1.6,
                                         width: 3.2, height: 3.2))
            }
        } else if style == .relief, shield > 0 {
            stroke(c, face, color(0xD99A53, 0.95), 1.8)
            let center = plate.point(0, 0.8, 0)
            let emblem = CGMutablePath()
            emblem.move(to: CGPoint(x: center.x, y: center.y - 8))
            emblem.addLine(to: CGPoint(x: center.x + 7, y: center.y - 4))
            emblem.addLine(to: CGPoint(x: center.x + 5, y: center.y + 5))
            emblem.addLine(to: CGPoint(x: center.x, y: center.y + 9))
            emblem.addLine(to: CGPoint(x: center.x - 5, y: center.y + 5))
            emblem.addLine(to: CGPoint(x: center.x - 7, y: center.y - 4))
            emblem.closeSubpath()
            stroke(c, emblem, color(0xF1CA89, 0.95), 1.0)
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

    private static func plinth(_ c: CGContext, _ size: CGSize, _ mesh: InstrumentMesh, _ scene: InstrumentScene) {
        guard let lowest = mesh.plates.max(by: { $0.camera.center.y < $1.camera.center.y }) else { return }
        let widthFactor = scene.style == .storage ? 1.08 : 1.20
        let halfWidth = lowest.halfWidth * widthFactor
        let halfDepth = lowest.halfDepth + 8
        let y = -lowest.thickness - 9
        let corners = [
            lowest.point(-halfWidth, y, -halfDepth),
            lowest.point(halfWidth, y, -halfDepth),
            lowest.point(halfWidth, y, halfDepth),
            lowest.point(-halfWidth, y, halfDepth)
        ]
        let shape = path(corners)
        let shadowCorners = corners.map { CGPoint(x: $0.x + 2, y: $0.y + 5) }
        let shadow = path(shadowCorners)
        c.saveGState()
        c.setFillColor(color(scene.dark ? 0x0D0D0C : 0xD4C5A8, 0.20))
        c.addPath(shadow)
        c.fillPath()
        c.addPath(shape)
        c.setFillColor(color(scene.dark ? 0x292722 : 0xC8A97E, scene.dark ? 0.88 : 0.14))
        c.fillPath()
        stroke(c, shape, color(scene.dark ? 0xD4B483 : 0xC8A97E, 0.78), 0.8)
        let spine = CGMutablePath()
        let spineTop = lowest.point(0, y - 1, -halfDepth + 3)
        let spineBottom = lowest.point(0, y - 1, halfDepth - 3)
        spine.move(to: spineTop)
        spine.addLine(to: spineBottom)
        stroke(c, spine, color(scene.dark ? 0xD4B483 : 0xC8A97E, 0.62), 0.6)
        c.restoreGState()
    }

    private static func airflow(_ c: CGContext, _ size: CGSize, _ mesh: InstrumentMesh, _ scene: InstrumentScene) {
        guard let bottomIndex = scene.readings.indices.last,
              let bottom = mesh.plates.first(where: { $0.index == bottomIndex }) else { return }
        let camera = bottom.camera
        let heat = scene.readings[bottomIndex].finish == .brick
        let ink = heat ? 0xCA5D42 : (scene.dark ? 0x8DE7C1 : 0x176B59)
        for row in 0..<3 {
            let y = -35.0 + 16 * Double(row)
            let ribbon = CGMutablePath()
            // Keep the cooling ribbons beneath the baseplate. Their right
            // tails stop before the cooling leader dot and horizontal HUD
            // segment so the thermal callout remains unobstructed.
            let points = (0...14).map { i -> CGPoint in
                let x = -110.0 + Double(i) * 10
                return camera.project(.init(x, y + 4 * sin(x / 38), -54)).point
            }
            ribbon.move(to: points[0])
            for point in points.dropFirst() { ribbon.addLine(to: point) }
            stroke(c, ribbon, color(ink, 0.84), 2.5)
            stroke(c, ribbon, color(0xE9FFF5, 0.46), 0.7)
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

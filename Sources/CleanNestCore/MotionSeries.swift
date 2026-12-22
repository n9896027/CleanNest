import Foundation

public struct ContentionHistory: Equatable, Sendable {
    public private(set) var points: [MultiAssistantConcurrencyReport] = []
    public init() {}

    public mutating func append(_ point: MultiAssistantConcurrencyReport) {
        guard point.sampledAt > .distantPast else { return }
        if let previous = points.last {
            guard point.generation > previous.generation, point.sampledAt > previous.sampledAt else { return }
        }
        points.append(point)
        if points.count > 20 { points.removeFirst() }
    }

    public mutating func release() { points.removeAll() }
}

public extension MultiAssistantConcurrencyReport {
    var connections: Set<String> {
        let hosts = (attributedSessions + unknownAttributionSessions).map { "\($0.id)|\($0.listeningPorts)" }
        return Set(hosts + sharedServices.map { "service|\($0.endpoint.lowercased())" })
    }
}

/// A cubic Hermite segment in sample time. A tangent is zero at extrema.
/// Both controls stay between adjacent observations, including irregular intervals.
public struct LoadSegment: Equatable, Sendable {
    public let start, end, control1, control2: CGPoint

    public static func segments(_ samples: [SustainedLoadSamplePoint],
                                metric: KeyPath<SustainedLoadSamplePoint, Double?>) -> [Self] {
        guard let origin = samples.first?.timestamp else { return [] }
        var result: [Self] = []
        var points: [CGPoint] = []
        func flush() {
            defer { points.removeAll(keepingCapacity: true) }
            guard points.count > 1 else { return }
            let slopes = zip(points, points.dropFirst()).map { ($1.y - $0.y) / ($1.x - $0.x) }
            func tangent(_ i: Int) -> CGFloat {
                if i == 0 { return slopes[0] }
                if i == slopes.count { return slopes[i - 1] }
                let a = slopes[i - 1], b = slopes[i]
                return a * b > 0 ? 2 / (1 / a + 1 / b) : 0
            }
            for i in slopes.indices {
                let a = points[i], b = points[i + 1], dx = (b.x - a.x) / 3
                result.append(Self(start: a, end: b,
                    control1: CGPoint(x: a.x + dx, y: a.y + tangent(i) * dx),
                    control2: CGPoint(x: b.x - dx, y: b.y - tangent(i + 1) * dx)))
            }
        }
        for point in samples {
            let x = point.timestamp.timeIntervalSince(origin)
            if let last = points.last, x <= last.x || x - last.x > 30 { flush() }
            guard let y = point[keyPath: metric], y.isFinite else { flush(); continue }
            points.append(CGPoint(x: x, y: y))
        }
        flush()
        return result
    }
}

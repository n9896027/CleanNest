import Foundation

public enum ThermalCurveInterpolation: String, Codable, Equatable, Sendable {
    case linear
    case smoothMonotonic
}

public struct ThermalCurvePoint: Equatable, Sendable, Codable {
    public var temperatureCelsius: Double
    public var percent: Double

    public init(temperatureCelsius: Double, percent: Double) {
        self.temperatureCelsius = temperatureCelsius
        self.percent = percent
    }
}

/// Fan-speed curve as a percentage of each fan's own hardware range.
/// Zero percent means the hardware minimum speed, never a stopped fan.
public struct ThermalControlCurve: Equatable, Sendable {
    public static let percentRange: ClosedRange<Double> = 0...100

    public let points: [ThermalCurvePoint]
    public let interpolation: ThermalCurveInterpolation

    public init?(points: [ThermalCurvePoint], interpolation: ThermalCurveInterpolation) {
        guard let normalized = Self.normalize(points) else { return nil }
        self.points = normalized
        self.interpolation = interpolation
    }

    public static let quiet = ThermalControlCurve(
        points: [
            ThermalCurvePoint(temperatureCelsius: 45, percent: 20),
            ThermalCurvePoint(temperatureCelsius: 65, percent: 35),
            ThermalCurvePoint(temperatureCelsius: 80, percent: 55),
            ThermalCurvePoint(temperatureCelsius: 92, percent: 80),
            ThermalCurvePoint(temperatureCelsius: 100, percent: 100)
        ],
        interpolation: .linear
    )!

    public static let balanced = ThermalControlCurve(
        points: [
            ThermalCurvePoint(temperatureCelsius: 40, percent: 28),
            ThermalCurvePoint(temperatureCelsius: 60, percent: 48),
            ThermalCurvePoint(temperatureCelsius: 75, percent: 68),
            ThermalCurvePoint(temperatureCelsius: 88, percent: 86),
            ThermalCurvePoint(temperatureCelsius: 98, percent: 100)
        ],
        interpolation: .linear
    )!

    public static let strongCooling = ThermalControlCurve(
        points: [
            ThermalCurvePoint(temperatureCelsius: 35, percent: 40),
            ThermalCurvePoint(temperatureCelsius: 50, percent: 62),
            ThermalCurvePoint(temperatureCelsius: 65, percent: 80),
            ThermalCurvePoint(temperatureCelsius: 78, percent: 92),
            ThermalCurvePoint(temperatureCelsius: 90, percent: 100)
        ],
        interpolation: .linear
    )!

    public func percent(at temperatureCelsius: Double) -> Double? {
        guard temperatureCelsius.isFinite, let first = points.first, let last = points.last else {
            return nil
        }
        if temperatureCelsius <= first.temperatureCelsius { return first.percent }
        if temperatureCelsius >= last.temperatureCelsius { return last.percent }
        for index in 1..<points.count {
            let upper = points[index]
            guard temperatureCelsius <= upper.temperatureCelsius else { continue }
            let lower = points[index - 1]
            let span = upper.temperatureCelsius - lower.temperatureCelsius
            guard span > 0 else { return nil }
            let raw = (temperatureCelsius - lower.temperatureCelsius) / span
            let progress: Double
            switch interpolation {
            case .linear:
                progress = raw
            case .smoothMonotonic:
                progress = raw * raw * (3 - 2 * raw)
            }
            return lower.percent + progress * (upper.percent - lower.percent)
        }
        return last.percent
    }

    public static func normalize(_ points: [ThermalCurvePoint]) -> [ThermalCurvePoint]? {
        guard points.count >= 2 else { return nil }
        var normalized: [ThermalCurvePoint] = []
        normalized.reserveCapacity(points.count)
        for point in points {
            guard point.temperatureCelsius.isFinite,
                  (0...125).contains(point.temperatureCelsius),
                  point.percent.isFinite else { return nil }
            let percent = min(percentRange.upperBound, max(percentRange.lowerBound, point.percent))
            if let previous = normalized.last,
               point.temperatureCelsius <= previous.temperatureCelsius + 0.05 {
                return nil
            }
            normalized.append(ThermalCurvePoint(
                temperatureCelsius: point.temperatureCelsius,
                percent: percent
            ))
        }
        return normalized
    }
}

public struct ThermalFanHardwareLimit: Equatable, Sendable, Codable {
    public var index: Int
    public var minRPM: Double
    public var maxRPM: Double

    public init(index: Int, minRPM: Double, maxRPM: Double) {
        self.index = index
        self.minRPM = minRPM
        self.maxRPM = maxRPM
    }

    public var isUsable: Bool {
        index >= 0
            && minRPM.isFinite
            && maxRPM.isFinite
            && minRPM > 0
            && maxRPM >= minRPM
            && maxRPM < 20_000
    }

    /// Maps one percentage onto this fan's hardware range. The result stays
    /// inside minRPM...maxRPM, so a zero request cannot stop the fan.
    public func rpm(forPercent percent: Double) -> Double? {
        guard isUsable, percent.isFinite else { return nil }
        let clamped = min(100, max(0, percent))
        let requested = minRPM + (clamped / 100) * (maxRPM - minRPM)
        return min(maxRPM, max(minRPM, requested))
    }
}

public struct ThermalFanTarget: Equatable, Sendable {
    public let index: Int
    public let rpm: Double

    public init(index: Int, rpm: Double) {
        self.index = index
        self.rpm = rpm
    }
}

public enum ThermalFanSyncMap {
    /// One shared percentage, scaled independently through each fan's limits.
    public static func linkedTargets(
        percent: Double,
        fans: [ThermalFanHardwareLimit]
    ) -> [ThermalFanTarget]? {
        guard !fans.isEmpty, percent.isFinite else { return nil }
        var targets: [ThermalFanTarget] = []
        targets.reserveCapacity(fans.count)
        for fan in fans {
            guard let rpm = fan.rpm(forPercent: percent), rpm > 0 else { return nil }
            targets.append(ThermalFanTarget(index: fan.index, rpm: rpm))
        }
        return targets
    }
}

public struct ThermalFanHysteresisConfiguration: Equatable, Sendable {
    public var deadbandCelsius: Double
    public var minimumHold: TimeInterval
    public var risePercentPerSecond: Double
    public var fallPercentPerSecond: Double

    public init(
        deadbandCelsius: Double = 3.5,
        minimumHold: TimeInterval = 12,
        risePercentPerSecond: Double = 40,
        fallPercentPerSecond: Double = 5
    ) {
        self.deadbandCelsius = deadbandCelsius
        self.minimumHold = minimumHold
        self.risePercentPerSecond = risePercentPerSecond
        self.fallPercentPerSecond = fallPercentPerSecond
    }
}

/// Raises the command quickly and delays reductions until the temperature has
/// fallen through a deadband and stayed there for a hold window.
public struct ThermalFanHysteresisController: Equatable, Sendable {
    public var configuration: ThermalFanHysteresisConfiguration
    public private(set) var commandedPercent: Double?
    private var anchorTemperatureCelsius: Double?
    private var holdStartedAt: Date?
    private var lastStepAt: Date?

    public init(configuration: ThermalFanHysteresisConfiguration = ThermalFanHysteresisConfiguration()) {
        self.configuration = configuration
    }

    public mutating func reset() {
        commandedPercent = nil
        anchorTemperatureCelsius = nil
        holdStartedAt = nil
        lastStepAt = nil
    }

    public mutating func step(
        temperatureCelsius: Double,
        curve: ThermalControlCurve,
        at now: Date
    ) -> Double? {
        guard temperatureCelsius.isFinite,
              let target = curve.percent(at: temperatureCelsius) else { return commandedPercent }
        guard let commanded = commandedPercent else {
            commandedPercent = target
            anchorTemperatureCelsius = temperatureCelsius
            lastStepAt = now
            holdStartedAt = nil
            return target
        }
        let elapsed = max(0, now.timeIntervalSince(lastStepAt ?? now))
        lastStepAt = now
        if target + 0.05 >= commanded {
            let allowance = configuration.risePercentPerSecond * elapsed
            let next = min(target, commanded + allowance)
            if next > commanded + 0.05 {
                anchorTemperatureCelsius = temperatureCelsius
                holdStartedAt = nil
            }
            commandedPercent = next
            return next
        }

        let anchor = anchorTemperatureCelsius ?? temperatureCelsius
        if temperatureCelsius > anchor - configuration.deadbandCelsius {
            holdStartedAt = nil
            commandedPercent = commanded
            return commanded
        }
        if holdStartedAt == nil {
            holdStartedAt = now
            commandedPercent = commanded
            return commanded
        }
        if now.timeIntervalSince(holdStartedAt!) < configuration.minimumHold {
            commandedPercent = commanded
            return commanded
        }
        let next = max(target, commanded - configuration.fallPercentPerSecond * elapsed)
        commandedPercent = next
        if abs(next - target) < 0.05 {
            anchorTemperatureCelsius = temperatureCelsius
            holdStartedAt = nil
        }
        return next
    }
}

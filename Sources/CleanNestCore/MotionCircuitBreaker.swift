import Foundation

public enum MotionUnit: String, CaseIterable, Sendable {
    case overview = "overview.scan", activity = "activity.receipt"
    case budget = "pro.budget", contention = "pro.contention", load = "pro.load", volume = "pro.volume"
    case scan = "cleanup.scan", confirm = "cleanup.confirm", execute = "cleanup.execute", restore = "cleanup.restore"
    case hud = "hud.state"
    case analyze = "analyze.static", applications = "applications.static"
    case containers = "containersAndSimulators.static", processes = "runtimeProcesses.static"
    case models = "models.static", agents = "agentWorkspace.static", status = "status.static"
    case doctor = "devDoctor.static", settings = "settings.static", menu = "menuBarPopover.static"
    case desktop = "desktopCardHUD.static", global = "global.static"

    public var milliseconds: Int {
        switch self {
        case .overview, .restore: 140
        case .activity, .scan, .confirm, .hud: 120
        case .contention, .execute: 160
        case .budget: 220
        case .load: 240
        case .volume: 200
        default: 0
        }
    }

    public var maxFPS: Int {
        milliseconds == 0 ? 0 : (self == .budget || self == .load ? 120 : 60)
    }

    public var priority: Int {
        switch self {
        case .execute, .restore, .volume: 3
        case .budget, .load, .confirm, .activity: 2
        default: 1
        }
    }
}

public struct MotionEnvironment: Equatable, Sendable {
    public var enabled = true, authorized = true, closed = false, terminating = false
    public var systemAsleep = false, screenAsleep = false
    public var visible = false, mounted = false, unoccluded = false, inViewport = false
    public var currentRoute = true, minimized = false, active = false
    public var lowPower = false, reduceMotion = false, swiftReduceMotion = false, severeHeat = false
    public init() {}

    public var visibility: SurfaceVisibilityState {
        if closed || !enabled || !authorized || terminating { return .closedReleased }
        if !mounted || !visible || minimized || !currentRoute || !inViewport { return .hidden }
        return unoccluded ? .visibleUnoccluded : .occluded
    }

    public var allowsSampling: Bool {
        visibility == .visibleUnoccluded && !systemAsleep && !screenAsleep && active && !lowPower && !severeHeat
    }
}

public struct MotionCircuitBreaker {
    public enum Decision: Equatable { case released, stopped, `static`, burst }
    public private(set) var deadline: Double?
    public private(set) var generation: UInt64 = 0
    public private(set) var tripped = false
    private var start = 0.0
    private let now: () -> Double

    public init(now: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime }) {
        self.now = now
    }

    public static func decide(_ e: MotionEnvironment, changed: Bool, expired: Bool, tripped: Bool) -> Decision {
        if e.visibility == .closedReleased { return .released }
        if e.systemAsleep || e.screenAsleep { return .stopped }
        if e.visibility != .visibleUnoccluded { return .stopped }
        if !e.active { return .static }
        if e.lowPower || e.reduceMotion || e.swiftReduceMotion || e.severeHeat { return .static }
        if !changed || expired || tripped { return .static }
        return .burst
    }

    @discardableResult
    public mutating func request(_ unit: MotionUnit, _ e: MotionEnvironment, changed: Bool, limit: Double? = nil) -> Decision {
        let t = now()
        let ceiling = min(deadline ?? .infinity, limit ?? .infinity)
        let decision = Self.decide(e, changed: changed && unit.maxFPS > 0,
                                   expired: t >= ceiling, tripped: tripped)
        guard decision == .burst else { cancel(); return decision }
        generation &+= 1
        start = t
        let end = t + Double(unit.milliseconds) / 1000
        deadline = min(ceiling, end)
        return decision
    }

    public func progress(for token: UInt64) -> Double {
        guard token == generation, let deadline, deadline > start else { return 1 }
        return min(1, max(0, (now() - start) / (deadline - start)))
    }

    public mutating func record(milliseconds: Double) {
        if !milliseconds.isFinite || milliseconds >= 2.5 { tripped = true; cancel() }
    }

    public mutating func cancel() {
        if deadline != nil { generation &+= 1 }
        deadline = nil
    }

    public mutating func reenter() { cancel(); tripped = false }

    public static func damped(_ fraction: Double) -> Double {
        let u = max(0, min(1, fraction))
        return (1 - (1 + 7*u) * exp(-7*u)) / (1 - 8 * exp(-7))
    }
}

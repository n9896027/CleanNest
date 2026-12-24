import Foundation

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

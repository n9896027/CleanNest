import Foundation

public struct CapsuleThermalState: Equatable, Sendable {
    public enum Mode: Equatable, Sendable {
        case unknown, idle, escort, serious, critical
        public static func isEscortTransition(_ old: Mode, _ new: Mode) -> Bool {
            switch (old, new) {
            case (.idle, .escort), (.escort, .idle): true
            default: false
            }
        }

        public var alarm: Bool { self == .serious || self == .critical }
    }
    public private(set) var sleepGeneration: UInt64 = 0
    public private(set) var wakeBoundary: Date?
    public private(set) var sleeping = false
    public private(set) var lastSample: Date?
    public private(set) var alarmTime: Date?
    public private(set) var level = NativeThermalState.unknown
    public private(set) var normalCount = 0
    public init() {}

    public mutating func setSleeping(_ asleep: Bool, now: Date = Date()) {
        guard sleeping != asleep else { return }
        sleeping = asleep
        if asleep { sleepGeneration &+= 1 } else { wakeBoundary = now }
        invalidate()
    }

    @discardableResult
    public mutating func observe(_ state: NativeThermalState?, at time: Date?, generation: UInt64) -> Bool {
        guard generation == sleepGeneration, !sleeping else { return false }
        if let time, let wakeBoundary, time < wakeBoundary { return false }
        if let time, let lastSample, time <= lastSample { return false }
        accept(state, at: time)
        return true
    }

    public mutating func observe(_ state: NativeThermalState?, at time: Date?) {
        observe(state, at: time, generation: sleepGeneration)
    }

    private mutating func accept(_ state: NativeThermalState?, at time: Date?) {
        guard let time else { invalidate(); return }
        if let lastSample, time <= lastSample { return }
        lastSample = time
        switch state {
        case .critical, .serious:
            if level != state { alarmTime = time }
            level = state ?? .unknown
            normalCount = 0
        case .nominal, .fair:
            if alarmTime != nil {
                normalCount += 1
                if normalCount < 2 { return }
            }
            alarmTime = nil
            level = state ?? .unknown
            normalCount = 0
        case .unknown, nil: invalidate()
        }
    }

    public mutating func invalidate() {
        normalCount = 0
        if alarmTime == nil { level = .unknown }
    }

    public func mode(escort: Bool) -> Mode {
        switch level {
        case .critical: .critical
        case .serious: .serious
        case .unknown: .unknown
        default: escort ? .escort : .idle
        }
    }
}

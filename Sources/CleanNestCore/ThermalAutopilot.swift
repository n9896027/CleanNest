import Foundation

public enum ThermalAutopilotPhase: Equatable, Sendable {
    case systemAutomatic
    case escort
}

public enum ThermalAutopilotCommand: Equatable, Sendable {
    case none
    case apply(percent: Double)
    case renew
    case handBack
}

public struct ThermalAutopilotInput: Equatable, Sendable {
    public var now: Date
    public var temperatureCelsius: Double?
    public var systemLoadWatts: Double?
    public var activeInference: Bool

    public init(
        now: Date,
        temperatureCelsius: Double?,
        systemLoadWatts: Double?,
        activeInference: Bool
    ) {
        self.now = now
        self.temperatureCelsius = temperatureCelsius
        self.systemLoadWatts = systemLoadWatts
        self.activeInference = activeInference
    }
}

public struct ThermalAutopilotStep: Equatable, Sendable {
    public var phase: ThermalAutopilotPhase
    public var command: ThermalAutopilotCommand
    public var fanPercent: Double?

    public init(phase: ThermalAutopilotPhase, command: ThermalAutopilotCommand, fanPercent: Double?) {
        self.phase = phase
        self.command = command
        self.fanPercent = fanPercent
    }
}

public struct ThermalAutopilotConfiguration: Equatable, Sendable {
    public var enterTemperatureCelsius: Double
    public var hysteresisCelsius: Double
    public var enterSustain: TimeInterval
    public var coolingHold: TimeInterval
    public var highLoadWatts: Double
    public var highLoadClearWatts: Double
    public var renewInterval: TimeInterval
    public var curve: ThermalControlCurve
    public var fanHysteresis: ThermalFanHysteresisConfiguration

    public init(
        enterTemperatureCelsius: Double = 78,
        hysteresisCelsius: Double = 4,
        enterSustain: TimeInterval = 20,
        coolingHold: TimeInterval = 45,
        highLoadWatts: Double = 20,
        highLoadClearWatts: Double = 12,
        renewInterval: TimeInterval = 60,
        curve: ThermalControlCurve = .strongCooling,
        fanHysteresis: ThermalFanHysteresisConfiguration = ThermalFanHysteresisConfiguration()
    ) {
        self.enterTemperatureCelsius = enterTemperatureCelsius
        self.hysteresisCelsius = hysteresisCelsius
        self.enterSustain = enterSustain
        self.coolingHold = coolingHold
        self.highLoadWatts = highLoadWatts
        self.highLoadClearWatts = highLoadClearWatts
        self.renewInterval = renewInterval
        self.curve = curve
        self.fanHysteresis = fanHysteresis
    }

    public var exitTemperatureCelsius: Double {
        enterTemperatureCelsius - hysteresisCelsius
    }
}

/// Decides when a sustained local-inference or high-power heat run should use
/// the strong cooling curve, and when control returns to the system.
public struct ThermalAutopilotEngine: Equatable, Sendable {
    public var configuration: ThermalAutopilotConfiguration
    public private(set) var phase: ThermalAutopilotPhase = .systemAutomatic
    private var conditionStartedAt: Date?
    private var recoveryStartedAt: Date?
    private var hysteresis: ThermalFanHysteresisController
    private var lastCommandAt: Date?
    private var lastAppliedPercent: Double?

    public init(configuration: ThermalAutopilotConfiguration = ThermalAutopilotConfiguration()) {
        self.configuration = configuration
        hysteresis = ThermalFanHysteresisController(configuration: configuration.fanHysteresis)
    }

    public mutating func disable() -> ThermalAutopilotStep {
        let wasEscort = phase == .escort
        phase = .systemAutomatic
        conditionStartedAt = nil
        recoveryStartedAt = nil
        lastCommandAt = nil
        lastAppliedPercent = nil
        hysteresis.reset()
        return ThermalAutopilotStep(
            phase: .systemAutomatic,
            command: wasEscort ? .handBack : .none,
            fanPercent: nil
        )
    }

    public mutating func advance(_ input: ThermalAutopilotInput) -> ThermalAutopilotStep {
        switch phase {
        case .systemAutomatic:
            return advanceAutomatic(input)
        case .escort:
            return advanceEscort(input)
        }
    }

    private mutating func advanceAutomatic(_ input: ThermalAutopilotInput) -> ThermalAutopilotStep {
        guard enteringCondition(input), let started = conditionStartedAt else {
            conditionStartedAt = nil
            return ThermalAutopilotStep(phase: .systemAutomatic, command: .none, fanPercent: nil)
        }
        guard input.now.timeIntervalSince(started) >= configuration.enterSustain else {
            return ThermalAutopilotStep(phase: .systemAutomatic, command: .none, fanPercent: nil)
        }
        phase = .escort
        conditionStartedAt = nil
        recoveryStartedAt = nil
        hysteresis.reset()
        return commandWhileEscorting(input, forceApply: true)
    }

    private mutating func advanceEscort(_ input: ThermalAutopilotInput) -> ThermalAutopilotStep {
        guard let temperature = input.temperatureCelsius, (10...120).contains(temperature) else {
            return disable()
        }
        let cooled = temperature <= configuration.exitTemperatureCelsius
        if cooled && loadIsClear(input) {
            if recoveryStartedAt == nil { recoveryStartedAt = input.now }
            if let recoveryStartedAt,
               input.now.timeIntervalSince(recoveryStartedAt) >= configuration.coolingHold {
                phase = .systemAutomatic
                self.recoveryStartedAt = nil
                conditionStartedAt = nil
                lastCommandAt = nil
                lastAppliedPercent = nil
                hysteresis.reset()
                return ThermalAutopilotStep(phase: .systemAutomatic, command: .handBack, fanPercent: nil)
            }
        } else {
            recoveryStartedAt = nil
        }
        return commandWhileEscorting(input, forceApply: false)
    }

    private mutating func commandWhileEscorting(
        _ input: ThermalAutopilotInput,
        forceApply: Bool
    ) -> ThermalAutopilotStep {
        guard let temperature = input.temperatureCelsius, (10...120).contains(temperature),
              let percent = hysteresis.step(
                temperatureCelsius: temperature,
                curve: configuration.curve,
                at: input.now
              ) else {
            return disable()
        }
        let changed = lastAppliedPercent.map { abs($0 - percent) >= 1 } ?? true
        let stale = lastCommandAt.map { input.now.timeIntervalSince($0) >= configuration.renewInterval } ?? true
        let command: ThermalAutopilotCommand
        if forceApply || changed {
            command = .apply(percent: percent)
            lastAppliedPercent = percent
            lastCommandAt = input.now
        } else if stale {
            command = .renew
            lastCommandAt = input.now
        } else {
            command = .none
        }
        return ThermalAutopilotStep(phase: .escort, command: command, fanPercent: percent)
    }

    private mutating func enteringCondition(_ input: ThermalAutopilotInput) -> Bool {
        guard loadIsActive(input),
              let temperature = input.temperatureCelsius,
              (10...120).contains(temperature),
              temperature >= configuration.enterTemperatureCelsius else {
            return false
        }
        if conditionStartedAt == nil { conditionStartedAt = input.now }
        return true
    }

    private func loadIsActive(_ input: ThermalAutopilotInput) -> Bool {
        if input.activeInference { return true }
        guard let watts = input.systemLoadWatts, watts.isFinite else { return false }
        return watts >= configuration.highLoadWatts
    }

    private func loadIsClear(_ input: ThermalAutopilotInput) -> Bool {
        if input.activeInference { return false }
        guard let watts = input.systemLoadWatts, watts.isFinite else { return true }
        return watts < configuration.highLoadClearWatts
    }
}

/// Active local inference, as already classified by the read-only matcher.
public enum ThermalInferenceActivity {
    public static func isActive(_ descriptors: [ActiveLocalModelDescriptor]) -> Bool {
        !descriptors.isEmpty
    }

    public static func isActive(
        runtime: LocalModelRuntimeSnapshot?,
        homeDirectory: URL? = nil
    ) -> Bool {
        isActive(ActiveLocalModelMatcher.descriptors(from: runtime, homeDirectory: homeDirectory))
    }
}

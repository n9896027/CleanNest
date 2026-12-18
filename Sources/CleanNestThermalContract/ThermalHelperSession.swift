import Foundation

/// Privileged fan session. Hardware limits are read from the actuator, then
/// every requested speed is clamped before a write. Losing the client, sleep,
/// an expired lease, or an explicit hand-back restores system control.
public final class ThermalHelperSession: @unchecked Sendable {
    private let actuator: ThermalFanActuator
    private let now: () -> Date
    private let lock = NSLock()
    private var deadline: Date?
    private var connectionAlive = true
    private var sleepImminent = false
    private var phase: ThermalHelperPhase = .systemAutomatic
    private var applied: [ThermalFanRPM] = []

    public init(actuator: ThermalFanActuator, now: @escaping () -> Date = Date.init) {
        self.actuator = actuator
        self.now = now
    }

    public func apply(_ request: ThermalHelperApplyRequest) -> ThermalHelperResponse {
        lock.lock()
        defer { lock.unlock() }
        if sleepImminent { return restoreLocked(failure: .systemWillSleep) }
        if !connectionAlive { return response(failure: .rejected) }
        guard request.lease.seconds <= ThermalLeaseGate.maximumSeconds else {
            return response(failure: .invalidRequest)
        }
        let count = actuator.fanCount()
        if count < 0 { return response(failure: .unavailable, fanCount: -1) }
        if count == 0 {
            phase = .fanlessUnsupported
            return response(failure: .fanlessUnsupported, fanCount: 0)
        }
        guard count <= 10 else { return response(failure: .invalidLimits, fanCount: count) }
        var limits: [PrivilegedFanLimit] = []
        for index in 0..<count {
            guard let limit = actuator.limits(for: index),
                  limit.index == index,
                  limit.isUsable else {
                return response(failure: .invalidLimits, fanCount: count)
            }
            limits.append(limit)
        }
        let planned: [ThermalFanRPM]
        if !request.rpmByFan.isEmpty {
            guard let absolute = planAbsolute(request.rpmByFan, limits: limits) else {
                return response(failure: .invalidLimits, fanCount: count)
            }
            planned = absolute
        } else if let percent = request.percent {
            guard let synced = planPercent(percent, limits: limits) else {
                return response(failure: .invalidRequest, fanCount: count)
            }
            planned = synced
        } else {
            return response(failure: .invalidRequest, fanCount: count)
        }
        for target in planned {
            guard actuator.forceRPM(target.rpm, fanIndex: target.index) else {
                return restoreLocked(failure: .writeFailed, count: count, force: true)
            }
        }
        applied = planned
        phase = .manualLease
        deadline = now().addingTimeInterval(request.lease.seconds)
        return response(fanCount: count)
    }

    public func renew(_ lease: ThermalControlLease) -> ThermalHelperResponse {
        lock.lock()
        defer { lock.unlock() }
        if sleepImminent { return restoreLocked(failure: .systemWillSleep) }
        if !connectionAlive { return response(failure: .rejected) }
        guard phase == .manualLease, deadline != nil else {
            return response(failure: .rejected)
        }
        guard lease.seconds <= ThermalLeaseGate.maximumSeconds else {
            return response(failure: .invalidRequest)
        }
        deadline = now().addingTimeInterval(lease.seconds)
        return response(fanCount: actuator.fanCount())
    }

    public func handBack() -> ThermalHelperResponse {
        lock.lock()
        defer { lock.unlock() }
        return restoreLocked(failure: .handedBack)
    }

    public func noteSleep() -> ThermalHelperResponse {
        lock.lock()
        defer { lock.unlock() }
        sleepImminent = true
        return restoreLocked(failure: .systemWillSleep)
    }

    public func noteWake() {
        lock.lock()
        sleepImminent = false
        lock.unlock()
    }

    public func noteConnection(alive: Bool) -> ThermalHelperResponse {
        lock.lock()
        defer { lock.unlock() }
        connectionAlive = alive
        guard alive else { return restoreLocked(failure: .connectionDropped) }
        return response(fanCount: max(0, actuator.fanCount()))
    }

    public func evaluateClock() -> ThermalHelperResponse {
        lock.lock()
        defer { lock.unlock() }
        if phase == .manualLease, let deadline, now() >= deadline {
            return restoreLocked(failure: .leaseExpired)
        }
        return response(fanCount: max(0, actuator.fanCount()))
    }

    public func status() -> ThermalHelperResponse {
        lock.lock()
        defer { lock.unlock() }
        if phase == .manualLease, let deadline, now() >= deadline {
            return restoreLocked(failure: .leaseExpired)
        }
        return response(fanCount: max(0, actuator.fanCount()))
    }

    private func planPercent(_ percent: Double, limits: [PrivilegedFanLimit]) -> [ThermalFanRPM]? {
        guard percent.isFinite else { return nil }
        var planned: [ThermalFanRPM] = []
        for limit in limits {
            guard let rpm = ThermalRPMClamp.synced(
                percent: percent,
                minimum: limit.minRPM,
                maximum: limit.maxRPM
            ), rpm > 0 else { return nil }
            planned.append(ThermalFanRPM(index: limit.index, rpm: rpm))
        }
        return planned
    }

    private func planAbsolute(_ requests: [ThermalFanRPM], limits: [PrivilegedFanLimit]) -> [ThermalFanRPM]? {
        var planned: [ThermalFanRPM] = []
        for request in requests.sorted(by: { $0.index < $1.index }) {
            guard let limit = limits.first(where: { $0.index == request.index }),
                  let rpm = ThermalRPMClamp.clamped(
                    request.rpm,
                    minimum: limit.minRPM,
                    maximum: limit.maxRPM
                  ),
                  rpm > 0 else { return nil }
            planned.append(ThermalFanRPM(index: request.index, rpm: rpm))
        }
        return planned.isEmpty ? nil : planned
    }

    @discardableResult
    private func restoreLocked(
        failure: ThermalHelperFailure? = nil,
        count explicitCount: Int? = nil,
        force: Bool = false
    ) -> ThermalHelperResponse {
        let count = explicitCount ?? actuator.fanCount()
        let hadManualControl = force || phase == .manualLease || !applied.isEmpty
        if hadManualControl, count > 0 {
            for index in 0..<min(count, 10) {
                _ = actuator.restoreAutomatic(fanIndex: index)
            }
        }
        deadline = nil
        applied = []
        phase = count == 0 ? .fanlessUnsupported : .systemAutomatic
        return response(failure: failure, fanCount: count)
    }

    private func response(
        failure: ThermalHelperFailure? = nil,
        fanCount: Int? = nil
    ) -> ThermalHelperResponse {
        let count = fanCount ?? actuator.fanCount()
        return ThermalHelperResponse(
            phase: phase,
            failure: failure,
            fanCount: max(-1, count),
            appliedRPM: applied
        )
    }
}

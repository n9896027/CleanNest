import Darwin
import Foundation

public enum ThermalMonotonicClock {
    public static func seconds() -> TimeInterval {
        var info = mach_timebase_info_data_t()
        guard mach_timebase_info(&info) == KERN_SUCCESS, info.denom != 0 else { return 0 }
        let nanos = mach_continuous_time() &* UInt64(info.numer) / UInt64(info.denom)
        return TimeInterval(nanos) / 1_000_000_000
    }
}

/// Privileged fan session. Hardware limits are read from the actuator, then
/// every requested speed is clamped before a write. Losing the lease owner,
/// sleep, an expired lease, or an explicit hand-back restores system control.
public final class ThermalHelperSession: @unchecked Sendable {
    private let actuator: ThermalFanActuator
    private let now: () -> TimeInterval
    private let lock = NSLock()
    private var deadline: TimeInterval?
    private var sleepImminent = false
    private var phase: ThermalHelperPhase = .systemAutomatic
    private var applied: [ThermalFanRPM] = []
    private var ownerConnectionID: UUID?
    private var lastFanCount = 0

    public init(
        actuator: ThermalFanActuator,
        now: @escaping () -> TimeInterval = ThermalMonotonicClock.seconds
    ) {
        self.actuator = actuator
        self.now = now
    }

    public func apply(
        _ request: ThermalHelperApplyRequest,
        owner: UUID = UUID()
    ) -> ThermalHelperResponse {
        lock.lock()
        defer { lock.unlock() }
        if sleepImminent { return restoreLocked(failure: .systemWillSleep) }
        guard request.lease.seconds <= ThermalLeaseGate.maximumSeconds else {
            return response(failure: .invalidRequest)
        }
        let count = remember(actuator.fanCount())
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
            let indexes = request.rpmByFan.map(\.index)
            guard Set(indexes).count == indexes.count else {
                return response(failure: .invalidRequest, fanCount: count)
            }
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
        ownerConnectionID = owner
        deadline = now() + request.lease.seconds
        return response(fanCount: count)
    }

    public func renew(_ lease: ThermalControlLease, owner: UUID) -> ThermalHelperResponse {
        lock.lock()
        defer { lock.unlock() }
        if sleepImminent { return restoreLocked(failure: .systemWillSleep) }
        guard phase == .manualLease, deadline != nil, ownerConnectionID == owner else {
            return response(failure: .rejected)
        }
        guard lease.seconds <= ThermalLeaseGate.maximumSeconds else {
            return response(failure: .invalidRequest)
        }
        deadline = now() + lease.seconds
        return response(fanCount: remember(actuator.fanCount()))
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

    /// Hands control back only when the connection that holds the lease closes.
    public func ownerDisconnected(_ id: UUID) -> ThermalHelperResponse {
        lock.lock()
        defer { lock.unlock() }
        guard ownerConnectionID == id else { return cachedResponse() }
        ownerConnectionID = nil
        return restoreLocked(failure: .connectionDropped)
    }

    public func evaluateClock() -> ThermalHelperResponse {
        lock.lock()
        defer { lock.unlock() }
        if phase == .systemAutomatic {
            return cachedResponse()
        }
        if phase == .manualLease, let deadline, now() >= deadline {
            return restoreLocked(failure: .leaseExpired)
        }
        return response(fanCount: remember(actuator.fanCount()))
    }

    public func status() -> ThermalHelperResponse {
        lock.lock()
        defer { lock.unlock() }
        if phase == .manualLease, let deadline, now() >= deadline {
            return restoreLocked(failure: .leaseExpired)
        }
        return response(fanCount: remember(actuator.fanCount()))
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
        var seen: Set<Int> = []
        for request in requests.sorted(by: { $0.index < $1.index }) {
            guard seen.insert(request.index).inserted,
                  let limit = limits.first(where: { $0.index == request.index }),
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
        let count = explicitCount ?? remember(actuator.fanCount())
        let hadManualControl = force || phase == .manualLease || !applied.isEmpty
        if hadManualControl, count > 0 {
            for index in 0..<min(count, 10) {
                _ = actuator.restoreAutomatic(fanIndex: index)
            }
        }
        deadline = nil
        applied = []
        ownerConnectionID = nil
        phase = count == 0 ? .fanlessUnsupported : .systemAutomatic
        if count >= 0 { lastFanCount = count }
        return response(failure: failure, fanCount: count)
    }

    private func remember(_ count: Int) -> Int {
        if count >= 0 { lastFanCount = count }
        return count
    }

    private func cachedResponse(failure: ThermalHelperFailure? = nil) -> ThermalHelperResponse {
        ThermalHelperResponse(
            phase: phase,
            failure: failure,
            fanCount: lastFanCount,
            appliedRPM: applied
        )
    }

    private func response(
        failure: ThermalHelperFailure? = nil,
        fanCount: Int? = nil
    ) -> ThermalHelperResponse {
        let count = fanCount ?? remember(actuator.fanCount())
        return ThermalHelperResponse(
            phase: phase,
            failure: failure,
            fanCount: max(-1, count),
            appliedRPM: applied
        )
    }
}

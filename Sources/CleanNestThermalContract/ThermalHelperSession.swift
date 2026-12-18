import Foundation

/// Privileged fan session. Hardware limits are read from the actuator, then
/// every requested speed is clamped before a write. Every mutating request
/// (`apply` / `renew`) must carry an independently verified offline CN1
/// credential, while `handBack` and `status` are always permitted without a
/// license. Losing the lease owner, sleep, an expired lease, a failed restore,
/// or an explicit hand-back restores system control and persists pending fans
/// until read-back confirms automatic mode.
public final class ThermalHelperSession: @unchecked Sendable {
    private let actuator: ThermalFanActuator
    private let now: () -> ContinuousClock.Instant
    private let recoveryJournal: ThermalRecoveryJournalProtocol?
    private let licenseVerifier: CN1LicenseVerifier
    private let lock = NSLock()

    private var deadline: ContinuousClock.Instant?
    private var owner: UUID?
    private var pendingAutomatic: Set<Int> = []
    private var corruptedJournalPending = false
    private var sleepImminent = false
    private var phase: ThermalHelperPhase = .systemAutomatic
    private var applied: [ThermalFanRPM] = []
    private var lastFanCount = 0

    public init(
        actuator: ThermalFanActuator,
        now: @escaping () -> ContinuousClock.Instant = { .now },
        recoveryJournal: ThermalRecoveryJournalProtocol? = nil,
        licenseVerifier: CN1LicenseVerifier = (try! CN1LicenseVerifier())
    ) {
        self.actuator = actuator
        self.now = now
        self.recoveryJournal = recoveryJournal
        self.licenseVerifier = licenseVerifier
    }

    /// Reconciles any unrecovered lease journal entries and any fans left in
    /// hardware manual mode after a crash or unclean exit. Does not require a
    /// connected GUI client or a CN1 credential.
    @discardableResult
    public func reconcileStartup() -> ThermalHelperResponse {
        lock.lock()
        defer { lock.unlock() }

        if let recoveryJournal {
            switch recoveryJournal.loadState() {
            case .clean:
                break
            case .pending(let fans):
                pendingAutomatic.formUnion(fans)
            case .corrupted:
                corruptedJournalPending = true
            }
        }

        let count = remember(actuator.fanCount())
        if count > 0 {
            let limit = min(count, 10)
            for index in 0..<limit {
                if corruptedJournalPending || actuator.isManualMode(fanIndex: index) == true {
                    pendingAutomatic.insert(index)
                }
            }
            if corruptedJournalPending {
                corruptedJournalPending = false
            }
        } else if count == 0 {
            corruptedJournalPending = false
        }

        if !pendingAutomatic.isEmpty || corruptedJournalPending {
            return restoreLocked(failure: .handedBack, count: count)
        }
        phase = count == 0 ? .fanlessUnsupported : .systemAutomatic
        return cachedResponse()
    }

    public func apply(_ request: ThermalHelperApplyRequest, owner: UUID = UUID()) -> ThermalHelperResponse {
        lock.lock()
        defer { lock.unlock() }
        if sleepImminent { return restoreLocked(failure: .systemWillSleep) }
        if phase == .restorePending { return restoreLocked() }
        if let deadline, now() >= deadline { return restoreLocked(failure: .leaseExpired) }
        if phase == .manualLease, self.owner != owner { return cachedResponse(failure: .rejected) }
        guard verifyCredential(request.cn1Credential) else {
            if phase == .manualLease, self.owner == owner {
                return restoreLocked(failure: .rejected)
            }
            return cachedResponse(failure: .rejected)
        }
        guard request.lease.seconds <= ThermalLeaseGate.maximumSeconds else {
            return response(failure: .invalidRequest)
        }
        let count = remember(actuator.fanCount())
        if count < 0 { return restoreLocked(failure: .unavailable, count: -1) }
        if count == 0 {
            return restoreLocked(failure: .fanlessUnsupported, count: 0)
        }
        guard count <= 10 else { return restoreLocked(failure: .invalidLimits, count: count) }
        var limits: [PrivilegedFanLimit] = []
        for index in 0..<count {
            guard let limit = actuator.limits(for: index),
                  limit.index == index,
                  limit.isUsable else {
                return restoreLocked(failure: .invalidLimits, count: count)
            }
            limits.append(limit)
        }
        let planned: [ThermalFanRPM]
        if !request.rpmByFan.isEmpty {
            guard request.percent == nil,
                  request.rpmByFan.count == count,
                  Set(request.rpmByFan.map(\.index)).count == count,
                  let absolute = planAbsolute(request.rpmByFan, limits: limits) else {
                return response(failure: .invalidRequest, fanCount: count)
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
            var nextPending = pendingAutomatic
            nextPending.insert(target.index)
            if let recoveryJournal, !recoveryJournal.recordPendingFans(nextPending) {
                return restoreLocked(failure: .writeFailed, count: count)
            }
            pendingAutomatic = nextPending
            guard actuator.forceRPM(target.rpm, fanIndex: target.index) else {
                return restoreLocked(failure: .writeFailed, count: count)
            }
        }
        applied = planned
        self.owner = owner
        phase = .manualLease
        deadline = now().advanced(by: .seconds(request.lease.seconds))
        return response(fanCount: count)
    }

    public func renew(_ request: ThermalHelperRenewRequest, owner: UUID) -> ThermalHelperResponse {
        lock.lock()
        defer { lock.unlock() }
        if sleepImminent { return restoreLocked(failure: .systemWillSleep) }
        if phase == .restorePending { return restoreLocked() }
        guard phase == .manualLease, self.owner == owner, let deadline else {
            return cachedResponse(failure: .rejected)
        }
        guard request.lease.seconds <= ThermalLeaseGate.maximumSeconds else {
            return response(failure: .invalidRequest)
        }
        let current = now()
        guard current < deadline else { return restoreLocked(failure: .leaseExpired) }
        guard verifyCredential(request.cn1Credential) else {
            return restoreLocked(failure: .rejected)
        }
        let count = remember(actuator.fanCount())
        guard count > 0, count == applied.count else {
            return restoreLocked(failure: .unavailable, count: count)
        }
        self.deadline = current.advanced(by: .seconds(request.lease.seconds))
        return response(fanCount: count)
    }

    public func renew(
        _ lease: ThermalControlLease,
        cn1Credential: String?,
        owner: UUID
    ) -> ThermalHelperResponse {
        renew(ThermalHelperRenewRequest(lease: lease, cn1Credential: cn1Credential), owner: owner)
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
        defer { lock.unlock() }
        if phase == .restorePending { _ = restoreLocked() }
        sleepImminent = false
    }

    /// Hands control back only when the connection that holds the lease closes.
    @discardableResult
    public func disconnect(owner: UUID) -> ThermalHelperResponse {
        lock.lock()
        defer { lock.unlock() }
        guard self.owner == owner else { return cachedResponse() }
        return restoreLocked(failure: .connectionDropped)
    }

    public func evaluateClock() -> ThermalHelperResponse {
        lock.lock()
        defer { lock.unlock() }
        if phase == .restorePending { return restoreLocked() }
        if phase == .systemAutomatic && pendingAutomatic.isEmpty && !corruptedJournalPending {
            return cachedResponse()
        }
        if let deadline, now() >= deadline {
            return restoreLocked(failure: .leaseExpired)
        }
        let count = remember(actuator.fanCount())
        if phase == .manualLease, count != applied.count {
            return restoreLocked(failure: .unavailable, count: count)
        }
        return response(fanCount: count)
    }

    public func status() -> ThermalHelperResponse {
        evaluateClock()
    }

    private func verifyCredential(_ credential: String?) -> Bool {
        guard let credential else { return false }
        return (try? licenseVerifier.verify(credential)) != nil
    }

    private func planPercent(_ percent: Double, limits: [PrivilegedFanLimit]) -> [ThermalFanRPM]? {
        var planned: [ThermalFanRPM] = []
        for limit in limits {
            guard let rpm = ThermalRPMClamp.synced(
                percent: percent,
                minimum: limit.minRPM,
                maximum: limit.maxRPM
            ) else { return nil }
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
                  ) else { return nil }
            planned.append(ThermalFanRPM(index: limit.index, rpm: rpm))
        }
        return planned
    }

    @discardableResult
    private func restoreLocked(
        failure: ThermalHelperFailure? = nil,
        count explicitCount: Int? = nil
    ) -> ThermalHelperResponse {
        deadline = nil
        owner = nil
        let count = explicitCount ?? remember(actuator.fanCount())
        if corruptedJournalPending {
            if count > 0 {
                for index in 0..<min(count, 10) {
                    pendingAutomatic.insert(index)
                }
                corruptedJournalPending = false
            } else if count == 0 {
                corruptedJournalPending = false
            }
        }

        for index in pendingAutomatic.sorted() {
            if actuator.restoreAutomatic(fanIndex: index) {
                pendingAutomatic.remove(index)
            }
        }
        applied.removeAll { !pendingAutomatic.contains($0.index) }

        guard pendingAutomatic.isEmpty, !corruptedJournalPending else {
            if !pendingAutomatic.isEmpty {
                _ = recoveryJournal?.recordPendingFans(pendingAutomatic)
            }
            phase = .restorePending
            return response(failure: .restoreFailed, fanCount: count)
        }

        if let recoveryJournal, !recoveryJournal.clear() {
            phase = .restorePending
            return response(failure: .restoreFailed, fanCount: count)
        }

        phase = count == 0 ? .fanlessUnsupported : .systemAutomatic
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
            fanCount: count,
            appliedRPM: applied
        )
    }
}

/// Bridges IOKit system power notifications to `ThermalHelperSession` so
/// `CanSleep -> WillNotSleep` never leaves a stuck write-refusal latch while
/// `WillSleep` always hands back fans and `HasPoweredOn` retries any
/// `.restorePending` fans before accepting new writes.
public final class ThermalPowerEventCoordinator: @unchecked Sendable {
    private let session: ThermalHelperSession
    private let allowPowerChange: () -> Void

    public init(
        session: ThermalHelperSession,
        allowPowerChange: @escaping () -> Void = {}
    ) {
        self.session = session
        self.allowPowerChange = allowPowerChange
    }

    public func handle(_ event: ThermalPowerEvent) {
        switch event {
        case .canSleep:
            allowPowerChange()
        case .willSleep:
            _ = session.noteSleep()
            allowPowerChange()
        case .willNotSleep:
            session.noteWake()
        case .hasPoweredOn:
            session.noteWake()
        }
    }
}

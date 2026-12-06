import Foundation

/// Coordinates disposable XPC service idle shutdown with generation guards and
/// cancellable `DispatchWorkItem` timers so a stale exit timer can never
/// terminate the process after a newer connection has been accepted.
public final class XPCIdleExitCoordinator: @unchecked Sendable {
    public typealias Scheduler = @Sendable (TimeInterval, DispatchWorkItem) -> Void

    private let lock = NSLock()
    private let idleGraceInterval: TimeInterval
    private let scheduleWorkItem: Scheduler
    private let onExit: @Sendable () -> Void

    private var liveConnections = 0
    private var connectionGeneration: UInt64 = 0
    private var pendingExitWorkItem: DispatchWorkItem?

    public init(
        idleGraceInterval: TimeInterval = 0.05,
        queue: DispatchQueue = .global(qos: .utility),
        scheduleWorkItem: Scheduler? = nil,
        onExit: @escaping @Sendable () -> Void
    ) {
        self.idleGraceInterval = idleGraceInterval
        self.scheduleWorkItem = scheduleWorkItem ?? { delay, item in
            queue.asyncAfter(deadline: .now() + delay, execute: item)
        }
        self.onExit = onExit
    }

    public func connectionAccepted() {
        lock.lock()
        connectionGeneration &+= 1
        liveConnections += 1
        pendingExitWorkItem?.cancel()
        pendingExitWorkItem = nil
        lock.unlock()
    }

    public func connectionDidInvalidate() {
        var scheduledItem: DispatchWorkItem?
        lock.lock()
        liveConnections = max(0, liveConnections - 1)
        pendingExitWorkItem?.cancel()
        pendingExitWorkItem = nil
        if liveConnections == 0 {
            let gen = connectionGeneration
            let item = DispatchWorkItem { [weak self] in
                self?.fireScheduledExitIfStillIdle(expectedGeneration: gen)
            }
            pendingExitWorkItem = item
            scheduledItem = item
        }
        lock.unlock()

        if let scheduledItem {
            scheduleWorkItem(idleGraceInterval, scheduledItem)
        }
    }

    func fireScheduledExitIfStillIdle(expectedGeneration gen: UInt64) {
        lock.lock()
        let shouldExit = liveConnections == 0 && connectionGeneration == gen
        if connectionGeneration == gen {
            pendingExitWorkItem = nil
        }
        lock.unlock()

        if shouldExit {
            onExit()
        }
    }
}

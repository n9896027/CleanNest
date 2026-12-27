import Combine
import Foundation
import CleanNestCore

struct CapsuleReadout: Equatable {
    var mode = CapsuleThermalState.Mode.unknown
    var alarmTime: Date?
    var standby = false
    var watts = "— W"
    var secondary = "—"
    var label = "实时读数"
    var count = 0

    var title: String {
        switch mode {
        case .unknown: CNL10n.string("未知")
        case .idle: standby ? CNL10n.string("热护航待命") : CNL10n.string("系统温控")
        case .escort: CNL10n.string("强冷护航")
        case .serious: CNL10n.string("高温降频")
        case .critical: CNL10n.string("严重过热")
        }
    }
}

/// A panel-scoped subscription. Sample time matters for hysteresis, not for equal-value redraws.
@MainActor
final class CapsuleReadoutModel: ObservableObject {
    @Published private(set) var value = CapsuleReadout()
    private(set) var secondaryTime: Date?
    private var subscriptions = Set<AnyCancellable>()
    private var thermal = CapsuleThermalState()
    private var pending = false
    private var sleeping = false
    private var windowSleeping = false
    private var systemSleeping = false
    var sleepGeneration: UInt64 { thermal.sleepGeneration }
    private var sample: NativeMonitorSample?
    private weak var store: AppStore?

    init(_ store: AppStore) {
        self.store = store
        store.monitorSleeping.sink { [weak self] asleep in
            self?.systemSleeping = asleep
            self?.syncSleep()
        }.store(in: &subscriptions)
        store.nativeMonitorSamplePublisher.sink { [weak self] sample in
            guard let self, !self.sleeping else { return }
            guard self.thermal.observe(sample?.thermalState, at: sample?.sampledAt,
                                       generation: self.sleepGeneration) else { return }
            self.sample = sample
            self.schedule()
        }.store(in: &subscriptions)
        Publishers.CombineLatest4(store.$thermalEscortActive, store.$thermalAutopilotEnabled,
                                  store.$cachedActiveLocalModelDescriptors, store.$proBandwidthSnapshot)
            .sink { [weak self] _ in self?.schedule() }
            .store(in: &subscriptions)
        publish()
    }

    func updateSleep(_ state: MotionEnvironment) {
        windowSleeping = state.systemAsleep || state.screenAsleep
        syncSleep()
    }

    private func syncSleep() {
        let next = windowSleeping || systemSleeping
        guard next != sleeping else { return }
        sleeping = next
        thermal.setSleeping(next)
        if sleeping { sample = nil }
        schedule()
    }

    private func schedule() {
        guard !pending else { return }
        pending = true
        // Combine emits during willSet. Read the coherent sample and escort state at the end of this turn.
        DispatchQueue.main.async { [weak self] in
            self?.pending = false
            self?.publish()
        }
    }

    private func publish() {
        guard let store else { return }
        let bandwidth = sleeping ? nil : store.proBandwidthSnapshot
        let hertz = sample?.clusterFrequencies?.clusters.compactMap(\.currentHertz).max()
        let secondary = HardwareMetricFallbackResolver.resolveCapsuleSecondaryMetric(
            liveBandwidthGBps: bandwidth?.totalGBps,
            peakClusterFrequencyGHz: hertz.map { $0 / 1_000_000_000 },
            temperatureCelsius: sample?.temperatureCelsius,
            sampledAt: bandwidth?.capturedAt ?? sample?.sampledAt)
        secondaryTime = secondary.sampledAt
        var next = CapsuleReadout()
        next.mode = thermal.mode(escort: store.thermalEscortActive)
        next.alarmTime = thermal.alarmTime
        next.standby = next.mode == .idle && store.thermalAutopilotEnabled
        if let watts = sample?.powerFlow.systemLoadWatts, watts.isFinite, watts >= 0 {
            next.watts = String(format: "%.1f W", watts)
        }
        // "带宽" is unified-memory bandwidth (GB/s); say so, so it never reads as network throughput.
        next.label = secondary.labelKey == "带宽" ? "内存带宽" : secondary.labelKey
        next.secondary = secondary.formattedValue
        next.count = store.activeLocalModelDescriptors.count
        if value != next { value = next }
    }
}

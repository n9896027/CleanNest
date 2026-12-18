import Foundation
import ServiceManagement
import CleanNestCore
import CleanNestMutation
import CleanNestThermalContract

extension AppStore {
    var thermalCurveChoice: ThermalCurveChoice {
        get { ThermalCurveChoice(rawValue: thermalCurveChoiceRaw) ?? .strong }
        set {
            thermalCurveChoiceRaw = newValue.rawValue
            thermalCoordinator.thermalCurveChoiceRaw = newValue.rawValue
            var configuration = thermalCoordinator.thermalAutopilotEngine.configuration
            configuration.curve = newValue.curve
            thermalCoordinator.thermalAutopilotEngine.configuration = configuration
            thermalAutopilotEngine.configuration = configuration
            guard !demoMode else { return }
            settings.set(newValue.rawValue, forKey: "thermalCurveChoice")
        }
    }

    var thermalControlLease: ThermalControlLease {
        get { ThermalControlLease(rawValue: thermalControlLeaseRaw) ?? .fifteenMinutes }
        set {
            thermalControlLeaseRaw = newValue.rawValue
            thermalCoordinator.thermalControlLeaseRaw = newValue.rawValue
            guard !demoMode else { return }
            settings.set(newValue.rawValue, forKey: "thermalControlLease")
        }
    }

    func refreshThermalSettings() {
        thermalCoordinator.refreshThermalSettings(fanCount: nativeMonitorSample?.fanCount)
        syncThermalStateFromCoordinator()
    }

    @discardableResult
    func activateOfflineLicense(_ credential: String) -> Bool {
        let activated = thermalCoordinator.activateOfflineLicense(credential)
        syncThermalStateFromCoordinator()
        return activated
    }

    func removeOfflineLicense() {
        thermalCoordinator.removeOfflineLicense()
        if !demoMode {
            settings.set(thermalCoordinator.thermalAutopilotEnabled, forKey: "thermalAutopilotEnabled")
        }
        syncThermalStateFromCoordinator()
    }

    /// Registers the helper. This is only called from the install button.
    func installThermalHelper() {
        thermalCoordinator.installThermalHelper(fanCount: nativeMonitorSample?.fanCount)
        syncThermalStateFromCoordinator()
    }

    func removeThermalHelper() {
        _ = thermalCoordinator.removeThermalHelper(fanCount: nativeMonitorSample?.fanCount)
        if !demoMode {
            settings.set(thermalCoordinator.thermalAutopilotEnabled, forKey: "thermalAutopilotEnabled")
        }
        syncThermalStateFromCoordinator()
    }

    func setThermalAutopilotEnabled(_ enabled: Bool) {
        let changed = thermalCoordinator.setThermalAutopilotEnabled(
            enabled,
            context: currentThermalSampleContext()
        )
        if changed, !demoMode {
            settings.set(thermalCoordinator.thermalAutopilotEnabled, forKey: "thermalAutopilotEnabled")
        }
        syncThermalStateFromCoordinator()
    }

    func applySelectedCurveNow() {
        guard let temperature = nativeMonitorSample?.temperatureCelsius,
              (10...120).contains(temperature),
              let percent = thermalCurveChoice.curve.percent(at: temperature) else {
            thermalControlMessage = "当前没有温度读数，没有写入转速。"
            thermalCoordinator.thermalControlMessage = thermalControlMessage
            return
        }
        applyManualThermalPercent(percent)
    }

    func applyManualThermalPercent(_ percent: Double) {
        let context = currentThermalSampleContext()
        let request = thermalCoordinator.prepareManualApply(percent: percent, context: context)
        if !demoMode {
            settings.set(thermalCoordinator.thermalAutopilotEnabled, forKey: "thermalAutopilotEnabled")
        }
        syncThermalStateFromCoordinator()
        guard let request else { return }
        dispatch(request)
    }

    @discardableResult
    func handBackThermalControl() -> ThermalHelperResponse? {
        let response = thermalCoordinator.handBackThermalControl()
        if !demoMode {
            settings.set(false, forKey: "thermalAutopilotEnabled")
        }
        syncThermalStateFromCoordinator()
        return response
    }

    func handBackThermalControlForSleep() {
        thermalCoordinator.handBackThermalControlForSleep()
        syncThermalStateFromCoordinator()
    }

    func considerThermalAutopilot(_ sample: NativeMonitorSample) {
        let context = ThermalSampleContext(
            monitorActive: nativeMonitorIsActive,
            refreshIntervalSeconds: menuBarConfiguration.refreshInterval.rawValue,
            fanCount: sample.fanCount,
            temperatureCelsius: sample.temperatureCelsius,
            sampledAt: sample.sampledAt,
            systemLoadWatts: sample.powerFlow.systemLoadWatts,
            activeInference: ThermalInferenceActivity.isActive(runtime: localModelRuntimeSnapshot)
        )
        let command = thermalCoordinator.considerAutopilot(sample: context)
        if !demoMode, !thermalCoordinator.thermalAutopilotEnabled, thermalAutopilotEnabled {
            settings.set(false, forKey: "thermalAutopilotEnabled")
        }
        syncThermalStateFromCoordinator()
        switch command {
        case .none:
            break
        case .apply(let request):
            dispatch(request)
        case .renew(let request):
            dispatchRenew(request)
        }
    }

    private func currentThermalSampleContext() -> ThermalSampleContext {
        ThermalSampleContext(
            monitorActive: nativeMonitorIsActive,
            refreshIntervalSeconds: menuBarConfiguration.refreshInterval.rawValue,
            fanCount: nativeMonitorSample?.fanCount,
            temperatureCelsius: nativeMonitorSample?.temperatureCelsius,
            sampledAt: nativeMonitorSample?.sampledAt,
            systemLoadWatts: nativeMonitorSample?.powerFlow.systemLoadWatts,
            activeInference: ThermalInferenceActivity.isActive(runtime: localModelRuntimeSnapshot)
        )
    }

    private func dispatch(_ request: ThermalHelperApplyRequest) {
        let client = thermalCoordinator.helperClient
        dispatchThermalWrite { generation in
            client.apply(request, generation: generation)
        }
    }

    private func dispatchRenew(_ request: ThermalHelperRenewRequest) {
        let client = thermalCoordinator.helperClient
        dispatchThermalWrite { generation in
            client.renew(request, generation: generation)
        }
    }

    private func dispatchThermalWrite(
        _ operation: @escaping @Sendable (UInt64) -> ThermalHelperResponse?
    ) {
        guard let ticket = thermalCoordinator.beginWrite() else { return }
        syncThermalStateFromCoordinator()
        Task { [weak self] in
            let response = await Task.detached(priority: .utility) {
                operation(ticket.generation)
            }.value
            guard let self else { return }
            self.thermalCoordinator.finishWrite(requestID: ticket.requestID, response: response)
            if !self.demoMode, !self.thermalCoordinator.thermalAutopilotEnabled {
                self.settings.set(false, forKey: "thermalAutopilotEnabled")
            }
            self.syncThermalStateFromCoordinator()
        }
    }

    private func syncThermalStateFromCoordinator() {
        thermalSuspended = thermalCoordinator.thermalSuspended
        thermalAutopilotEnabled = thermalCoordinator.thermalAutopilotEnabled
        thermalAutopilotEngine = thermalCoordinator.thermalAutopilotEngine
        thermalLicenseTierKey = thermalCoordinator.thermalLicenseTierKey
        thermalLicenseSuffix = thermalCoordinator.thermalLicenseSuffix
        thermalLicenseSeats = thermalCoordinator.thermalLicenseSeats
        thermalHelperStatusKey = thermalCoordinator.thermalHelperStatusKey
        thermalFanless = thermalCoordinator.thermalFanless
        thermalControlMessage = thermalCoordinator.thermalControlMessage
        thermalManualPercent = thermalCoordinator.thermalManualPercent
        thermalControlInFlight = thermalCoordinator.thermalControlInFlight
        thermalControlRequestID = thermalCoordinator.thermalControlRequestID
    }
}

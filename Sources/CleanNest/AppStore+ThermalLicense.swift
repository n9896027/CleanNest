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
            var configuration = thermalAutopilotEngine.configuration
            configuration.curve = newValue.curve
            thermalAutopilotEngine.configuration = configuration
            guard !demoMode else { return }
            settings.set(newValue.rawValue, forKey: "thermalCurveChoice")
        }
    }

    var thermalControlLease: ThermalControlLease {
        get { ThermalControlLease(rawValue: thermalControlLeaseRaw) ?? .fifteenMinutes }
        set {
            thermalControlLeaseRaw = newValue.rawValue
            guard !demoMode else { return }
            settings.set(newValue.rawValue, forKey: "thermalControlLease")
        }
    }

    func refreshThermalSettings() {
        refreshOfflineLicenseStatus()
        switch ThermalHelperService.status() {
        case .enabled:
            thermalHelperStatusKey = "已启用"
        case .requiresApproval:
            thermalHelperStatusKey = "需要批准"
        case .notRegistered, .notFound:
            thermalHelperStatusKey = "未安装"
        @unknown default:
            thermalHelperStatusKey = "未启用"
        }
        if nativeMonitorSample?.fanCount == 0 {
            thermalFanless = true
        }
    }

    @discardableResult
    func activateOfflineLicense(_ credential: String) -> Bool {
        guard !demoMode else {
            thermalControlMessage = "演示模式不保存许可。"
            return false
        }
        do {
            let store = try CN1LicenseStore.live()
            _ = try store.activate(credential)
            thermalControlMessage = ""
            refreshOfflineLicenseStatus()
            return true
        } catch {
            thermalControlMessage = "凭证无效，未写入。"
            return false
        }
    }

    func removeOfflineLicense() {
        guard !demoMode else {
            thermalControlMessage = "演示模式不保存许可。"
            return
        }
        do {
            try CN1LicenseStore.live().remove()
            thermalAutopilotEnabled = false
            settings.set(false, forKey: "thermalAutopilotEnabled")
            handBackThermalControlForSleep()
            thermalControlMessage = "已移除本地许可。"
            refreshOfflineLicenseStatus()
        } catch {
            thermalControlMessage = "未能移除本地许可。"
        }
    }

    /// Registers the helper. This is only called from the install button.
    func installThermalHelper() {
        guard !demoMode else {
            thermalControlMessage = "演示模式不安装温控助手。"
            return
        }
        guard nativeMonitorSample?.fanCount != 0 else {
            thermalFanless = true
            thermalControlMessage = "这台 Mac 没有风扇，不能手动控速。"
            return
        }
        guard offlineLicenseIsActive else {
            thermalControlMessage = "需要有效的离线许可。"
            return
        }
        do {
            try ThermalHelperService.register()
            thermalControlMessage = ""
        } catch {
            thermalControlMessage = "未能安装温控助手。"
        }
        refreshThermalSettings()
    }

    func removeThermalHelper() {
        handBackIfHelperConnected()
        do {
            try ThermalHelperService.unregister()
            thermalControlMessage = ""
        } catch {
            thermalControlMessage = "未能移除温控助手。"
        }
        refreshThermalSettings()
    }

    func setThermalAutopilotEnabled(_ enabled: Bool) {
        if enabled, !offlineLicenseIsActive {
            thermalControlMessage = "需要有效的离线许可。"
            return
        }
        let wasEnabled = thermalAutopilotEnabled
        thermalAutopilotEnabled = enabled
        if !demoMode {
            settings.set(enabled, forKey: "thermalAutopilotEnabled")
        }
        guard wasEnabled, !enabled else { return }
        let step = thermalAutopilotEngine.disable()
        if step.command == .handBack {
            handBackIfHelperConnected()
            thermalControlMessage = "已交还系统温控。"
        }
    }

    func applySelectedCurveNow() {
        guard let temperature = nativeMonitorSample?.temperatureCelsius,
              let percent = thermalCurveChoice.curve.percent(at: temperature) else {
            thermalControlMessage = "当前没有温度读数，没有写入转速。"
            return
        }
        applyManualThermalPercent(percent)
    }

    func applyManualThermalPercent(_ percent: Double) {
        let clamped = min(100, max(0, percent))
        guard clamped.isFinite else { return }
        if thermalAutopilotEnabled {
            setThermalAutopilotEnabled(false)
        }
        guard fanWriteIsAllowed() else { return }
        thermalManualPercent = clamped
        dispatch(ThermalHelperApplyRequest(percent: clamped, lease: thermalControlLease))
    }

    func handBackThermalControl() {
        thermalManualPercent = nil
        if thermalAutopilotEnabled {
            _ = thermalAutopilotEngine.disable()
            thermalAutopilotEnabled = false
            if !demoMode {
                settings.set(false, forKey: "thermalAutopilotEnabled")
            }
        }
        handBackIfHelperConnected()
        thermalControlMessage = "已交还系统温控。"
    }

    func handBackThermalControlForSleep() {
        thermalControlInFlight = false
        thermalManualPercent = nil
        _ = thermalAutopilotEngine.disable()
        handBackIfHelperConnected()
    }

    func considerThermalAutopilot(_ sample: NativeMonitorSample) {
        guard thermalAutopilotEnabled, !demoMode, !thermalControlInFlight else { return }
        guard offlineLicenseIsActive else { return }
        guard let fanCount = sample.fanCount else { return }
        if fanCount == 0 {
            thermalFanless = true
            return
        }
        thermalFanless = false
        guard ThermalHelperService.status() == .enabled else { return }
        let input = ThermalAutopilotInput(
            now: sample.sampledAt,
            temperatureCelsius: sample.temperatureCelsius,
            systemLoadWatts: sample.powerFlow.systemLoadWatts,
            activeInference: ThermalInferenceActivity.isActive(runtime: localModelRuntimeSnapshot)
        )
        let step = thermalAutopilotEngine.advance(input)
        switch step.command {
        case .none:
            break
        case .apply(let percent):
            dispatch(ThermalHelperApplyRequest(percent: percent, lease: thermalControlLease))
        case .renew:
            dispatchRenew()
        case .handBack:
            handBackIfHelperConnected()
            thermalControlMessage = "已交还系统温控。"
        }
    }

    private func refreshOfflineLicenseStatus() {
        guard !demoMode else {
            thermalLicenseTierKey = "未激活"
            thermalLicenseSuffix = ""
            thermalLicenseSeats = 0
            return
        }
        guard let status = try? CN1LicenseStore.live().status() else {
            thermalLicenseTierKey = "未激活"
            thermalLicenseSuffix = ""
            thermalLicenseSeats = 0
            return
        }
        switch status.tier {
        case .foundingPro:
            thermalLicenseTierKey = "创始专业版"
        case .teamPack:
            thermalLicenseTierKey = "团队席位"
        }
        thermalLicenseSuffix = status.maskedLicenseID
        thermalLicenseSeats = status.seats
    }

    private func fanWriteIsAllowed() -> Bool {
        if nativeMonitorSample?.fanCount == 0 {
            thermalFanless = true
            thermalControlMessage = "这台 Mac 没有风扇，不能手动控速。"
            return false
        }
        guard nativeMonitorSample?.fanCount != nil else {
            thermalControlMessage = "没有读到风扇数量，不会写入转速。"
            return false
        }
        guard offlineLicenseIsActive else {
            thermalControlMessage = "需要有效的离线许可。"
            return false
        }
        guard ThermalHelperService.status() == .enabled else {
            thermalControlMessage = "助手尚未安装，没有写入转速。"
            return false
        }
        return true
    }

    private func dispatch(_ request: ThermalHelperApplyRequest) {
        guard !thermalControlInFlight else { return }
        thermalControlInFlight = true
        Task { [weak self] in
            let response = await Task.detached(priority: .utility) {
                ThermalHelperClient.shared.apply(request)
            }.value
            guard let self else { return }
            self.thermalControlInFlight = false
            self.noteThermalResponse(response)
        }
    }

    private func dispatchRenew() {
        guard !thermalControlInFlight else { return }
        thermalControlInFlight = true
        let lease = thermalControlLease
        Task { [weak self] in
            let response = await Task.detached(priority: .utility) {
                ThermalHelperClient.shared.renew(lease)
            }.value
            guard let self else { return }
            self.thermalControlInFlight = false
            if response?.failure != nil {
                self.noteThermalResponse(response)
            }
        }
    }

    private var offlineLicenseIsActive: Bool {
        guard !demoMode else { return false }
        return (try? CN1LicenseStore.live().status()) != nil
    }

    private func handBackIfHelperConnected() {
        ThermalHelperClient.shared.handBack()
    }

    private func noteThermalResponse(_ response: ThermalHelperResponse?) {
        guard let response else {
            thermalControlMessage = "转速写入失败，已交还系统温控。"
            return
        }
        if response.phase == .fanlessUnsupported || response.failure == .fanlessUnsupported {
            thermalFanless = true
            thermalControlMessage = "这台 Mac 没有风扇，不能手动控速。"
            return
        }
        if response.failure == .handedBack || response.phase == .systemAutomatic {
            thermalControlMessage = "已交还系统温控。"
            return
        }
        if response.failure != nil {
            thermalControlMessage = "转速写入失败，已交还系统温控。"
            return
        }
        thermalControlMessage = "已写入转速。"
    }
}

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
            let resolved = resolvedThermalCurve(newValue)
            var configuration = thermalCoordinator.thermalAutopilotEngine.configuration
            configuration.curve = resolved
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
        if demoMode {
            if nativeMonitorSample?.fanCount == 0 { thermalFanless = true }
            return
        }
        thermalCoordinator.refreshThermalSettings(fanCount: nativeMonitorSample?.fanCount)
        syncThermalStateFromCoordinator()
        switch thermalCoordinator.helperService.status() {
        case .notRegistered:
            thermalHelperStatusKey = "未注册"
        case .notFound:
            thermalHelperStatusKey = "未找到"
        default:
            break
        }
    }

    func probeThermalHardwareIfNeeded() {
        guard !demoMode, nativeMonitorSample?.fanCount == nil else { return }
        let configuration = menuBarConfiguration
        Task { [weak self] in
            guard let self else { return }
            guard let probed = await self.sampleForCurrentWake(configuration) else { return }
            guard self.nativeMonitorSample?.fanCount == nil else { return }
            self.nativeMonitorSample = probed
            if let count = probed.fanCount {
                let fanless = count == 0
                if self.thermalFanless != fanless { self.thermalFanless = fanless }
            }
            self.refreshThermalSettings()
        }
    }

    @discardableResult
    func activateOfflineLicense(_ credential: String) -> Bool {
        let wasUnlocked = proLicenseOverview.isProUnlocked
        let activated = thermalCoordinator.activateOfflineLicense(credential)
        if !activated && !demoMode {
            do {
                let verifier = try CN1LicenseVerifier()
                _ = try verifier.verify(credential)
            } catch let error as CN1LicenseError {
                thermalCoordinator.thermalControlMessage = licenseErrorMessage(error)
            } catch {
                // Keep coordinator message for storage or unexpected failures.
            }
        }
        syncThermalStateFromCoordinator()
        if activated && proLicenseOverview.isProUnlocked {
            if !wasUnlocked {
                preferredVisualSkin = .cosmic
                if !demoMode {
                    settings.set(CNVisualSkin.cosmic.rawValue, forKey: Self.preferredVisualSkinKey)
                    settings.set(true, forKey: Self.threeTierSkinMigratedKey)
                }
            }
            isCosmicPreviewActive = false
            showingUpgradeClassicDefaultNotice = false
        }
        return activated
    }

    func removeOfflineLicense() {
        thermalCoordinator.removeOfflineLicense()
        thermalEscortActive = false
        isCosmicPreviewActive = false
        if !thermalCoordinator.hasActiveControl {
            thermalLeaseDeadline = nil
        }
        if !demoMode {
            settings.set(thermalCoordinator.thermalAutopilotEnabled, forKey: "thermalAutopilotEnabled")
        }
        syncThermalStateFromCoordinator()
    }

    /// Registers the helper. This is only called from the install button.
    func installThermalHelper() {
        thermalCoordinator.installThermalHelper(fanCount: nativeMonitorSample?.fanCount)
        syncThermalStateFromCoordinator()
        if !demoMode {
            switch thermalCoordinator.helperService.status() {
            case .notRegistered:
                thermalHelperStatusKey = "未注册"
            case .notFound:
                thermalHelperStatusKey = "未找到"
            default:
                break
            }
        }
    }

    func removeThermalHelper() {
        let removed = thermalCoordinator.removeThermalHelper(fanCount: nativeMonitorSample?.fanCount)
        thermalEscortActive = false
        if removed {
            thermalLeaseDeadline = nil
        }
        if !demoMode {
            settings.set(thermalCoordinator.thermalAutopilotEnabled, forKey: "thermalAutopilotEnabled")
        }
        syncThermalStateFromCoordinator()
        if !demoMode {
            switch thermalCoordinator.helperService.status() {
            case .notRegistered:
                thermalHelperStatusKey = "未注册"
            case .notFound:
                thermalHelperStatusKey = "未找到"
            default:
                break
            }
        }
    }

    func setThermalAutopilotEnabled(_ enabled: Bool) {
        let changed = thermalCoordinator.setThermalAutopilotEnabled(
            enabled,
            context: currentThermalSampleContext()
        )
        if !thermalCoordinator.thermalAutopilotEnabled {
            thermalEscortActive = false
            if !thermalCoordinator.hasActiveControl {
                thermalLeaseDeadline = nil
            }
        }
        if changed, !demoMode {
            settings.set(thermalCoordinator.thermalAutopilotEnabled, forKey: "thermalAutopilotEnabled")
        }
        syncThermalStateFromCoordinator()
    }

    func applySelectedCurveNow() {
        guard let temperature = nativeMonitorSample?.temperatureCelsius,
              (10...120).contains(temperature),
              let percent = resolvedThermalCurve(thermalCurveChoice).percent(at: temperature) else {
            thermalControlMessage = "当前没有温度读数，没有写入转速。"
            thermalCoordinator.thermalControlMessage = thermalControlMessage
            return
        }
        applyManualThermalPercent(percent)
    }

    func applyManualThermalPercent(_ percent: Double) {
        let context = currentThermalSampleContext()
        let request = thermalCoordinator.prepareManualApply(percent: percent, context: context)
        if !thermalCoordinator.thermalAutopilotEnabled {
            thermalEscortActive = false
        }
        if !demoMode {
            settings.set(thermalCoordinator.thermalAutopilotEnabled, forKey: "thermalAutopilotEnabled")
        }
        syncThermalStateFromCoordinator()
        guard let request else { return }
        dispatch(request)
    }

    func applyManualFanPercents(_ percents: [Double]) {
        if thermalCoordinator.thermalAutopilotEnabled {
            thermalCoordinator.thermalAutopilotEnabled = false
            _ = thermalCoordinator.thermalAutopilotEngine.disable()
            thermalEscortActive = false
            if !demoMode {
                settings.set(false, forKey: "thermalAutopilotEnabled")
            }
        }
        let context = currentThermalSampleContext()
        guard let credential = thermalCoordinator.authorizedCredential(for: context) else {
            syncThermalStateFromCoordinator()
            return
        }
        let limits = (nativeMonitorSample?.fanLimits ?? []).filter(\.isUsable)
        guard !limits.isEmpty, percents.count >= limits.count else {
            thermalControlMessage = "没有读到这台风扇的安全转速范围，不会写入。"
            thermalCoordinator.thermalControlMessage = thermalControlMessage
            return
        }
        var targets: [ThermalFanRPM] = []
        var accepted: [Double] = []
        for (offset, limit) in limits.enumerated() {
            let percent = min(100, max(0, percents[offset]))
            guard percent.isFinite, let rpm = limit.rpm(forPercent: percent), rpm > 0 else {
                thermalControlMessage = "没有读到这台风扇的安全转速范围，不会写入。"
                thermalCoordinator.thermalControlMessage = thermalControlMessage
                return
            }
            accepted.append(percent)
            targets.append(ThermalFanRPM(index: limit.index, rpm: rpm))
        }
        thermalFanPercents = accepted
        thermalCoordinator.thermalManualPercent = accepted.first ?? 0
        syncThermalStateFromCoordinator()
        dispatch(
            ThermalHelperApplyRequest(
                rpmByFan: targets,
                lease: thermalControlLease,
                cn1Credential: credential
            )
        )
    }

    func setThermalFansLinked(_ linked: Bool) {
        thermalFansLinked = linked
        guard !demoMode else { return }
        settings.set(linked, forKey: "thermalFansLinked")
    }

    @discardableResult
    func replaceCustomCurve(points: [ThermalCurvePoint]) -> Bool {
        guard let curve = ThermalControlCurve(points: points, interpolation: .linear) else { return false }
        thermalCustomPoints = curve.points
        thermalCurveChoiceRaw = ThermalCurveChoice.custom.rawValue
        thermalCoordinator.thermalCurveChoiceRaw = ThermalCurveChoice.custom.rawValue
        var configuration = thermalCoordinator.thermalAutopilotEngine.configuration
        configuration.curve = curve
        thermalCoordinator.thermalAutopilotEngine.configuration = configuration
        thermalAutopilotEngine.configuration = configuration
        guard !demoMode else { return true }
        settings.set(ThermalCurveChoice.custom.rawValue, forKey: "thermalCurveChoice")
        if let data = try? JSONEncoder().encode(curve.points) {
            settings.set(data, forKey: "thermalCustomCurvePoints")
        }
        return true
    }

    func resolvedThermalCurve(_ choice: ThermalCurveChoice) -> ThermalControlCurve {
        if choice == .custom,
           let curve = ThermalControlCurve(points: thermalCustomPoints, interpolation: .linear) {
            return curve
        }
        return choice.curve
    }

    func openThermalHelperApprovalSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    func noteThermalLeaseClock(_ now: Date) {
        guard !demoMode, let deadline = thermalLeaseDeadline, now >= deadline else { return }
        _ = handBackThermalControl()
    }

    @discardableResult
    func handBackThermalControl() -> ThermalHelperResponse? {
        thermalEscortActive = false
        let response = thermalCoordinator.handBackThermalControl()
        if thermalCoordinator.confirmedHandBack(response) || demoMode {
            thermalLeaseDeadline = nil
        }
        if !demoMode {
            settings.set(false, forKey: "thermalAutopilotEnabled")
        }
        syncThermalStateFromCoordinator()
        return response
    }

    func handBackThermalControlForSleep() {
        thermalEscortActive = false
        thermalLeaseDeadline = nil
        thermalCoordinator.handBackThermalControlForSleep()
        syncThermalStateFromCoordinator()
    }

    func considerThermalAutopilot(_ sample: NativeMonitorSample) {
        // quietMenuBar excludes active control, pending writes, escort and UI demand.
        // The coordinator would return nil here. Avoid re-publishing every thermal
        // field and reloading the inactive Pro settings for each passive reading.
        if sample.thermalState == .nominal, quietMenuBar, thermalLeaseDeadline == nil,
           !proLicenseOverview.isProUnlocked, !proAutopilotEnabled, !proAutopilotOrphanExitConfirmed {
            return
        }
        let context = currentThermalSampleContext(for: sample)
        let command = thermalCoordinator.considerAutopilot(sample: context)
        thermalEscortActive = thermalCoordinator.thermalAutopilotEngine.phase == .escort
        if !thermalCoordinator.hasActiveControl && !thermalEscortActive {
            thermalLeaseDeadline = nil
        }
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

    func currentThermalSampleContext(for sample: NativeMonitorSample? = nil) -> ThermalSampleContext {
        let sample = sample ?? nativeMonitorSample
        return ThermalSampleContext(
            monitorActive: nativeMonitorIsActive,
            refreshIntervalSeconds: menuBarConfiguration.refreshInterval.rawValue,
            fanCount: sample?.fanCount,
            temperatureCelsius: sample?.temperatureCelsius,
            sampledAt: sample?.sampledAt,
            systemLoadWatts: sample?.powerFlow.systemLoadWatts,
            activeInference: ThermalInferenceActivity.isActive(activeLocalModelDescriptors)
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
            let isCurrent = self.thermalCoordinator.thermalControlRequestID == ticket.requestID
            self.thermalCoordinator.finishWrite(requestID: ticket.requestID, response: response)
            if isCurrent {
                if response?.phase == .manualLease, response?.failure == nil {
                    self.thermalLeaseDeadline = Date().addingTimeInterval(self.thermalControlLease.seconds)
                } else {
                    self.thermalLeaseDeadline = nil
                    self.thermalEscortActive = self.thermalCoordinator.thermalAutopilotEngine.phase == .escort
                }
            }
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
        syncProLicenseOverviewFromThermalState()
    }

    private func licenseErrorMessage(_ error: CN1LicenseError) -> String {
        switch error {
        case .malformed:
            return "凭证格式不正确，未写入。"
        case .invalidSignature:
            return "凭证签名无法通过校验，未写入。"
        case .incompatible:
            return "凭证与 CleanNest 不兼容，未写入。"
        case .invalidPublicKey:
            return "凭证无效，未写入。"
        }
    }
}

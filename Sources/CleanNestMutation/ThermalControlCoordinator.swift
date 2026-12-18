import Foundation
import ServiceManagement
import CleanNestCore
import CleanNestThermalContract

public struct ThermalSampleContext: Equatable, Sendable {
    public var monitorActive: Bool
    public var refreshIntervalSeconds: Int
    public var fanCount: Int?
    public var temperatureCelsius: Double?
    public var sampledAt: Date?
    public var systemLoadWatts: Double?
    public var activeInference: Bool

    public init(
        monitorActive: Bool,
        refreshIntervalSeconds: Int,
        fanCount: Int?,
        temperatureCelsius: Double?,
        sampledAt: Date?,
        systemLoadWatts: Double? = nil,
        activeInference: Bool = false
    ) {
        self.monitorActive = monitorActive
        self.refreshIntervalSeconds = refreshIntervalSeconds
        self.fanCount = fanCount
        self.temperatureCelsius = temperatureCelsius
        self.sampledAt = sampledAt
        self.systemLoadWatts = systemLoadWatts
        self.activeInference = activeInference
    }
}

public enum ThermalControlCommand: Equatable, Sendable {
    case apply(ThermalHelperApplyRequest)
    case renew(ThermalHelperRenewRequest)
}

/// Deterministic App-side thermal control coordinator with injectable license,
/// RPC, service registration, and production-signing dependencies.
public final class ThermalControlCoordinator {
    public let licenseStore: ThermalLicenseStoreControlling
    public let helperClient: ThermalHelperControlling
    public let helperService: ThermalHelperServiceControlling
    public let selfMatchesProduction: () -> Bool
    public let now: () -> Date

    public var demoMode: Bool
    public var thermalSuspended = false
    public var thermalAutopilotEnabled = false
    public var thermalCurveChoiceRaw = "strong"
    public var thermalControlLeaseRaw = "fifteenMinutes"
    public var thermalAutopilotEngine = ThermalAutopilotEngine()
    public var thermalLicenseTierKey = "未激活"
    public var thermalLicenseSuffix = ""
    public var thermalLicenseSeats = 0
    public var thermalHelperStatusKey = "未安装"
    public var thermalFanless = false
    public var thermalControlMessage = ""
    public var thermalManualPercent: Double?
    public var thermalControlInFlight = false
    public var thermalControlRequestID = UUID()

    public init(
        demoMode: Bool = false,
        licenseStore: ThermalLicenseStoreControlling = LiveThermalLicenseStore(),
        helperClient: ThermalHelperControlling = ThermalHelperClient.shared,
        helperService: ThermalHelperServiceControlling = LiveThermalHelperService(),
        selfMatchesProduction: @escaping () -> Bool = {
            ThermalHelperTrust.selfMatchesProduction(bundleID: ThermalHelperTrust.clientBundleID)
        },
        now: @escaping () -> Date = Date.init
    ) {
        self.demoMode = demoMode
        self.licenseStore = licenseStore
        self.helperClient = helperClient
        self.helperService = helperService
        self.selfMatchesProduction = selfMatchesProduction
        self.now = now
    }

    public var hasActiveControl: Bool {
        thermalAutopilotEnabled || thermalManualPercent != nil || thermalControlInFlight
    }

    public var thermalControlLease: ThermalControlLease {
        ThermalControlLease(rawValue: thermalControlLeaseRaw) ?? .fifteenMinutes
    }

    public func refreshThermalSettings(fanCount: Int?) {
        refreshOfflineLicenseStatus()
        switch helperService.status() {
        case .enabled:
            thermalHelperStatusKey = "已启用"
        case .requiresApproval:
            thermalHelperStatusKey = "需要批准"
        case .notRegistered, .notFound:
            thermalHelperStatusKey = "未安装"
        @unknown default:
            thermalHelperStatusKey = "未启用"
        }
        if fanCount == 0 {
            thermalFanless = true
        }
    }

    public func refreshOfflineLicenseStatus() {
        guard !demoMode else {
            thermalLicenseTierKey = "未激活"
            thermalLicenseSuffix = ""
            thermalLicenseSeats = 0
            return
        }
        guard let status = licenseStore.status() else {
            thermalLicenseTierKey = "未激活"
            thermalLicenseSuffix = ""
            thermalLicenseSeats = 0
            if hasActiveControl {
                _ = handBackThermalControl()
            }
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

    @discardableResult
    public func activateOfflineLicense(_ credential: String) -> Bool {
        guard !demoMode else {
            thermalControlMessage = "演示模式不保存许可。"
            return false
        }
        do {
            _ = try licenseStore.activate(credential)
            thermalControlMessage = ""
            refreshOfflineLicenseStatus()
            return true
        } catch {
            thermalControlMessage = "凭证无效，未写入。"
            return false
        }
    }

    public func removeOfflineLicense() {
        guard !demoMode else {
            thermalControlMessage = "演示模式不保存许可。"
            return
        }
        do {
            try licenseStore.remove()
            let hadControl = hasActiveControl
            let response = hadControl ? handBackThermalControl() : nil
            refreshOfflineLicenseStatus()
            if !hadControl || confirmedHandBack(response) {
                thermalControlMessage = "已移除本地许可。"
            }
        } catch {
            thermalControlMessage = "未能移除本地许可。"
        }
    }

    public func installThermalHelper(fanCount: Int?) {
        guard !demoMode else {
            thermalControlMessage = "演示模式不安装温控助手。"
            return
        }
        guard selfMatchesProduction() else {
            thermalControlMessage = "温控助手需要正式签名的 CleanNest。"
            return
        }
        guard let fanCount, fanCount > 0 else {
            if fanCount == 0 {
                thermalFanless = true
                thermalControlMessage = "这台 Mac 没有风扇，不能手动控速。"
            } else {
                thermalControlMessage = "尚未读取到风扇数量，暂不安装温控助手。"
            }
            return
        }
        guard licenseStore.verifiedCredential() != nil else {
            thermalControlMessage = "温控需要有效的离线许可。"
            return
        }
        do {
            try helperService.register()
            thermalControlMessage = ""
        } catch {
            thermalControlMessage = "未能安装温控助手。"
        }
        refreshThermalSettings(fanCount: fanCount)
    }

    /// Always attempts hand-back independent of license state and refuses to
    /// unregister an enabled helper unless automatic fan control is confirmed.
    @discardableResult
    public func removeThermalHelper(fanCount: Int? = nil) -> Bool {
        let serviceStatus = helperService.status()
        let response = handBackThermalControl()
        if serviceStatus == .enabled, !confirmedHandBack(response) {
            return false
        }
        do {
            try helperService.unregister()
            thermalControlMessage = ""
            refreshThermalSettings(fanCount: fanCount)
            return true
        } catch {
            thermalControlMessage = "未能移除温控助手。"
            refreshThermalSettings(fanCount: fanCount)
            return false
        }
    }

    public func setThermalAutopilotEnabled(
        _ enabled: Bool,
        context: ThermalSampleContext
    ) -> Bool {
        if enabled, authorizedCredential(for: context) == nil {
            return false
        }
        let wasEnabled = thermalAutopilotEnabled
        thermalAutopilotEnabled = enabled
        if wasEnabled && !enabled {
            _ = handBackThermalControl()
        }
        return true
    }

    public func prepareManualApply(
        percent: Double,
        context: ThermalSampleContext
    ) -> ThermalHelperApplyRequest? {
        guard percent.isFinite else { return nil }
        let clamped = min(100, max(0, percent))
        if thermalAutopilotEnabled {
            thermalAutopilotEnabled = false
            _ = thermalAutopilotEngine.disable()
        }
        guard let credential = authorizedCredential(for: context) else { return nil }
        thermalManualPercent = clamped
        return ThermalHelperApplyRequest(
            percent: clamped,
            lease: thermalControlLease,
            cn1Credential: credential
        )
    }

    @discardableResult
    public func handBackThermalControl() -> ThermalHelperResponse? {
        thermalManualPercent = nil
        thermalControlRequestID = UUID()
        thermalControlInFlight = false
        _ = thermalAutopilotEngine.disable()
        if thermalAutopilotEnabled {
            thermalAutopilotEnabled = false
        }
        let response = helperClient.handBack()
        reportHandBack(response)
        return response
    }

    public func handBackThermalControlForSleep() {
        thermalSuspended = true
        thermalControlRequestID = UUID()
        thermalControlInFlight = false
        thermalManualPercent = nil
        _ = thermalAutopilotEngine.disable()
        _ = helperClient.handBack()
    }

    public func noteWake() {
        thermalSuspended = false
    }

    public func considerAutopilot(
        sample: ThermalSampleContext
    ) -> ThermalControlCommand? {
        guard !demoMode, !thermalSuspended, hasActiveControl else { return nil }
        guard let verified = licenseStore.verifiedCredential(),
              let fanCount = sample.fanCount, fanCount > 0,
              let temperature = sample.temperatureCelsius, (10...120).contains(temperature),
              let sampledAt = sample.sampledAt,
              isFreshSample(sampledAt: sampledAt, refreshIntervalSeconds: sample.refreshIntervalSeconds),
              sample.monitorActive,
              helperService.status() == .enabled else {
            if sample.fanCount == 0 {
                thermalFanless = true
            }
            _ = handBackThermalControl()
            return nil
        }
        thermalFanless = false
        guard thermalAutopilotEnabled, !thermalControlInFlight else { return nil }
        let input = ThermalAutopilotInput(
            now: sampledAt,
            temperatureCelsius: temperature,
            systemLoadWatts: sample.systemLoadWatts,
            activeInference: sample.activeInference
        )
        let step = thermalAutopilotEngine.advance(input)
        switch step.command {
        case .none:
            return nil
        case .apply(let percent):
            return .apply(
                ThermalHelperApplyRequest(
                    percent: percent,
                    lease: thermalControlLease,
                    cn1Credential: verified.credential
                )
            )
        case .renew:
            return .renew(
                ThermalHelperRenewRequest(
                    lease: thermalControlLease,
                    cn1Credential: verified.credential
                )
            )
        case .handBack:
            thermalControlRequestID = UUID()
            reportHandBack(helperClient.handBack())
            return nil
        }
    }

    public func beginWrite() -> (requestID: UUID, generation: UInt64)? {
        guard !thermalControlInFlight else { return nil }
        let id = UUID()
        thermalControlRequestID = id
        thermalControlInFlight = true
        let generation = helperClient.writeGeneration()
        return (id, generation)
    }

    public func finishWrite(requestID: UUID, response: ThermalHelperResponse?) {
        guard thermalControlRequestID == requestID else { return }
        thermalControlInFlight = false
        if response?.phase == .manualLease, response?.failure == nil {
            thermalControlMessage = "已写入转速。"
        } else {
            if response?.phase == .fanlessUnsupported || response?.failure == .fanlessUnsupported {
                thermalFanless = true
            }
            _ = handBackThermalControl()
        }
    }

    public func authorizedCredential(for context: ThermalSampleContext) -> String? {
        guard !demoMode, !thermalSuspended else { return nil }
        guard let verified = licenseStore.verifiedCredential() else {
            thermalControlMessage = "温控需要有效的离线许可。"
            return nil
        }
        guard context.monitorActive,
              let sampledAt = context.sampledAt,
              isFreshSample(sampledAt: sampledAt, refreshIntervalSeconds: context.refreshIntervalSeconds),
              let temperature = context.temperatureCelsius,
              (10...120).contains(temperature) else {
            return nil
        }
        if context.fanCount == 0 {
            thermalFanless = true
            thermalControlMessage = "这台 Mac 没有风扇，不能手动控速。"
            return nil
        }
        guard let fanCount = context.fanCount, fanCount > 0 else {
            thermalControlMessage = "没有读到风扇数量，不会写入转速。"
            return nil
        }
        guard helperService.status() == .enabled else {
            thermalControlMessage = "助手尚未安装，没有写入转速。"
            return nil
        }
        return verified.credential
    }

    public func confirmedHandBack(_ response: ThermalHelperResponse?) -> Bool {
        guard response?.failure == .handedBack else { return false }
        return response?.phase == .systemAutomatic || response?.phase == .fanlessUnsupported
    }

    private func reportHandBack(_ response: ThermalHelperResponse?) {
        thermalControlMessage = confirmedHandBack(response)
            ? "已交还系统温控。"
            : "未确认系统已接管风扇，请重试。"
    }

    private func isFreshSample(sampledAt: Date, refreshIntervalSeconds: Int) -> Bool {
        let maxAge = Double(max(5, 2 * refreshIntervalSeconds))
        return (0...maxAge).contains(now().timeIntervalSince(sampledAt))
    }
}

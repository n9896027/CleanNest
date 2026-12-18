import SwiftUI
import CleanNestThermalContract

struct ThermalSettingsSection: View {
    @ObservedObject var store: AppStore
    @State private var credentialDraft = ""
    @State private var manualPercent = 40.0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if store.thermalFanless {
                Text(CNL10n.string("这台 Mac 没有风扇，不能手动控速。"))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            licenseCard
            helperCard
            curveCard
            if !store.thermalControlMessage.isEmpty {
                Text(CNL10n.string(store.thermalControlMessage))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { store.refreshThermalSettings() }
    }

    private var licenseCard: some View {
        SurfaceCard(title: "离线许可", symbol: "checkmark.seal", tint: CNTheme.accent) {
            VStack(alignment: .leading, spacing: 8) {
                Text(CNL10n.string(store.thermalLicenseTierKey))
                    .font(.system(size: 14, weight: .semibold))
                if !store.thermalLicenseSuffix.isEmpty {
                    Text(CNL10n.format("凭证编号尾号 %@", store.thermalLicenseSuffix))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                    Text(CNL10n.format("席位 %d", store.thermalLicenseSeats))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                SecureField(CNL10n.string("粘贴 CN1 凭证"), text: $credentialDraft)
                    .textFieldStyle(.roundedBorder)
                HStack(spacing: 8) {
                    Button(CNL10n.string("激活")) {
                        if store.activateOfflineLicense(credentialDraft) {
                            credentialDraft = ""
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    Button(CNL10n.string("移除本地凭证")) {
                        credentialDraft = ""
                        store.removeOfflineLicense()
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var helperCard: some View {
        SurfaceCard(title: "温控助手", symbol: "fan", tint: CNTheme.cyan) {
            VStack(alignment: .leading, spacing: 8) {
                Text(CNL10n.string(store.thermalHelperStatusKey))
                    .font(.system(size: 14, weight: .semibold))
                Text(CNL10n.string("只有你点击安装时才会请求管理员权限。"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button(CNL10n.string("安装温控助手")) {
                        store.installThermalHelper()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.thermalFanless || store.thermalLicenseTierKey == "未激活")
                    Button(CNL10n.string("移除温控助手")) {
                        store.removeThermalHelper()
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var curveCard: some View {
        SurfaceCard(title: "温控曲线", symbol: "thermometer.medium", tint: CNTheme.warning) {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: Binding(
                    get: { store.thermalAutopilotEnabled },
                    set: { store.setThermalAutopilotEnabled($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(CNL10n.string("热护航"))
                        Text(CNL10n.string("检测到本机推理或持续高负载时切到所选曲线，冷却后交还系统温控。"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                Picker(CNL10n.string("温控曲线"), selection: Binding(
                    get: { store.thermalCurveChoice },
                    set: { store.thermalCurveChoice = $0 }
                )) {
                    ForEach(ThermalCurveChoice.allCases) { choice in
                        Text(CNL10n.string(choice.titleKey)).tag(choice)
                    }
                }
                .pickerStyle(.segmented)
                Picker(CNL10n.string("租约"), selection: Binding(
                    get: { store.thermalControlLease },
                    set: { store.thermalControlLease = $0 }
                )) {
                    Text(CNL10n.string("租约 15 分钟")).tag(ThermalControlLease.fifteenMinutes)
                    Text(CNL10n.string("租约 30 分钟")).tag(ThermalControlLease.thirtyMinutes)
                    Text(CNL10n.string("租约 1 小时")).tag(ThermalControlLease.oneHour)
                }
                .pickerStyle(.segmented)
                Text(CNL10n.string("手动转速会关闭热护航。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Slider(
                    value: $manualPercent,
                    in: 0...100,
                    step: 1,
                    onEditingChanged: { editing in
                        if !editing { store.applyManualThermalPercent(manualPercent) }
                    }
                )
                .disabled(store.thermalFanless || store.thermalLicenseTierKey == "未激活")
                HStack(spacing: 8) {
                    Button(CNL10n.string("按当前温度应用")) {
                        store.applySelectedCurveNow()
                    }
                    .buttonStyle(.bordered)
                    .disabled(store.thermalFanless || store.thermalLicenseTierKey == "未激活")
                    Button(CNL10n.string("交还系统温控")) {
                        store.handBackThermalControl()
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }
}

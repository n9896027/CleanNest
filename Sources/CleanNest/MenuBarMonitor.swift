import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI
import CleanNestCore

extension MenuBarMetric {
    var displayName: String {
        switch self {
        case .cpu: return "CPU"
        case .memory: return CNL10n.string("内存")
        case .temperature: return CNL10n.string("温度")
        case .network: return CNL10n.string("网络")
        case .disk: return CNL10n.string("磁盘")
        case .gpu: return "GPU"
        case .fan: return CNL10n.string("风扇")
        case .battery: return CNL10n.string("电池")
        }
    }

    var symbol: String {
        switch self {
        case .cpu: return "cpu"
        case .memory: return "memorychip"
        case .temperature: return "thermometer.medium"
        case .network: return "arrow.up.arrow.down"
        case .disk: return "internaldrive"
        case .gpu: return "rectangle.3.group"
        case .fan: return "fan"
        case .battery: return "battery.75percent"
        }
    }

    var tint: Color {
        if CNThemeSkinContext.isCosmic { return cosmicTint }
        switch self {
        case .cpu: return CNTheme.accent
        case .memory: return CNTheme.mint
        case .temperature: return CNTheme.warning
        case .network: return CNTheme.cyan
        case .disk: return CNTheme.success
        case .gpu: return CNTheme.mint
        case .fan: return Color.teal
        case .battery: return CNTheme.success
        }
    }

    /// Cosmic Sovereign warm copper-amber-champagne family: every sparkline stays distinguishable
    /// while never crossing into the cool cyan band.
    var cosmicTint: Color {
        switch self {
        case .cpu: return CNSurfaceTokens.cosmicAmberGold                                   // #DFA87F
        case .memory: return CNSurfaceTokens.cosmicChampagne                                // #F4DCBC
        case .temperature: return CNTheme.warning
        case .network: return Color(red: 0.910, green: 0.745, blue: 0.557)                  // #E8BE8E
        case .disk: return Color(red: 0.788, green: 0.573, blue: 0.373)                     // #C9925F
        case .gpu: return Color(red: 0.937, green: 0.800, blue: 0.627)                      // #EFCCA0
        case .fan: return CNSurfaceTokens.cosmicCopperGlow                                  // #B87D52
        case .battery: return Color(red: 0.851, green: 0.737, blue: 0.592)                  // #D9BC97
        }
    }

    var normalizedGraphRange: ClosedRange<Double>? {
        switch self {
        case .cpu, .memory, .disk, .gpu, .battery: return 0...100
        case .temperature: return 20...105
        case .network, .fan: return nil
        }
    }

    var compactLabel: String {
        switch self {
        case .cpu: return "CPU"
        case .memory: return "MEM"
        case .temperature: return "TEMP"
        case .network: return "NET"
        case .disk: return "SSD"
        case .gpu: return "GPU"
        case .fan: return "FAN"
        case .battery: return "BAT"
        }
    }
}

extension NativeMetricHealthLevel {
    var menuBarMarker: String {
        switch self {
        case .normal: return ""
        case .warning: return "!"
        case .critical: return "!!"
        }
    }

    var highlightColor: Color? {
        switch self {
        case .normal: return nil
        case .warning: return CNTheme.warning
        case .critical: return CNTheme.danger
        }
    }

    var highlightNSColor: NSColor? {
        switch self {
        case .normal: return nil
        case .warning: return .systemOrange
        case .critical: return .systemRed
        }
    }

    var badgeText: String? {
        switch self {
        case .normal: return nil
        case .warning: return "警告"
        case .critical: return "严重"
        }
    }

    var badgeSymbol: String? {
        switch self {
        case .normal: return nil
        case .warning: return "exclamationmark"
        case .critical: return "exclamationmark.triangle.fill"
        }
    }

    var badgeStyle: StatusPill.Style {
        switch self {
        case .normal: return .neutral
        case .warning: return .warning
        case .critical: return .danger
        }
    }
}

struct NativeMetricReading: Equatable {
    let values: [String]
    let accessibilityValue: String
}

extension NativeMonitorSample {
    func healthSummary(
        _ metric: MenuBarMetric,
        thresholds: NativeAlertThresholds = .defaults
    ) -> String? {
        switch (metric, healthLevel(for: metric, thresholds: thresholds)) {
        case (_, .normal): return nil
        case (.memory, .warning): return "内存压力警告"
        case (.memory, .critical): return "内存压力严重"
        case (.temperature, .warning): return "温度偏高"
        case (.temperature, .critical): return "温度过高"
        case (.disk, .warning): return "磁盘空间紧张"
        case (.disk, .critical): return "磁盘空间严重不足"
        case (.fan, .warning): return "风扇高速散热"
        case (.fan, .critical): return "高温与风扇高负载"
        case (.battery, .warning): return "电量较低"
        case (.battery, .critical): return "电量严重不足"
        case (.cpu, _), (.network, _), (.gpu, _): return nil
        }
    }

    func isAvailable(_ metric: MenuBarMetric) -> Bool {
        switch metric {
        case .temperature:
            return temperatureCelsius != nil || batteryTemperatureCelsius != nil
        case .fan:
            return fanCount.map { $0 > 0 } == true && fanRPM != nil
        case .battery:
            return batteryLevel != nil
        default:
            return value(for: metric) != nil
        }
    }

    func menuBarValue(
        _ metric: MenuBarMetric,
        temperatureUnit: MenuBarTemperatureUnit = .celsius,
        diskDisplayMode: MenuBarDiskDisplayMode = .freeSpace
    ) -> String {
        switch metric {
        case .cpu:
            return "CPU " + compactPercent(cpuUsage)
        case .memory:
            return CNL10n.string("内存") + " " + compactPercent(memoryUsedPercent)
        case .temperature:
            return CNL10n.string("温度") + " " + compactTemperature(temperatureUnit)
        case .network:
            return "↓" + compactRate(networkDownloadBytesPerSecond)
                + " ↑" + compactRate(networkUploadBytesPerSecond)
        case .disk:
            let diskText = compactDiskText(mode: diskDisplayMode)
            if diskDisplayMode == .freeSpace, diskFreeBytes != nil {
                return CNL10n.string("可用") + " " + diskText
            }
            return CNL10n.string("磁盘") + " " + diskText
        case .gpu:
            return "GPU " + compactPercent(gpuUsage)
        case .fan:
            return fanRPM.map { CNL10n.string("风扇") + " " + String(Int($0.rounded())) }
                ?? (CNL10n.string("风扇") + " —")
        case .battery:
            return CNL10n.string("电池") + " " + compactPercent(batteryLevel)
        }
    }

    func compactTopValue(
        _ metric: MenuBarMetric,
        temperatureUnit: MenuBarTemperatureUnit,
        diskDisplayMode: MenuBarDiskDisplayMode = .freeSpace
    ) -> String {
        switch metric {
        case .cpu: return compactPercent(cpuUsage)
        case .memory: return compactPercent(memoryUsedPercent)
        case .temperature: return compactTemperature(temperatureUnit)
        case .network:
            return "↓" + compactRate(networkDownloadBytesPerSecond)
                + " ↑" + compactRate(networkUploadBytesPerSecond)
        case .disk: return compactDiskText(mode: diskDisplayMode)
        case .gpu: return compactPercent(gpuUsage)
        case .fan: return fanRPM.map { String(Int($0.rounded())) } ?? "—"
        case .battery: return compactPercent(batteryLevel)
        }
    }

    func compactNetworkRateTexts() -> (upload: String, download: String) {
        (
            upload: compactRatePerSecond(networkUploadBytesPerSecond),
            download: compactRatePerSecond(networkDownloadBytesPerSecond)
        )
    }

    func detailedValue(
        _ metric: MenuBarMetric,
        temperatureUnit: MenuBarTemperatureUnit = .celsius
    ) -> String {
        metricReading(metric, temperatureUnit: temperatureUnit).accessibilityValue
    }

    func metricReading(
        _ metric: MenuBarMetric,
        temperatureUnit: MenuBarTemperatureUnit = .celsius
    ) -> NativeMetricReading {
        switch metric {
        case .cpu:
            let value = compactPercent(cpuUsage)
            return NativeMetricReading(values: [value], accessibilityValue: value)
        case .memory:
            guard let percent = memoryUsedPercent else {
                let value = CNL10n.string("暂不可用")
                return NativeMetricReading(values: [value], accessibilityValue: value)
            }
            let percentText = compactPercent(percent)
            if let used = memoryUsedBytes, let total = memoryTotalBytes {
                let usedText = CleanNestFormatting.memoryBytes(used)
                let totalText = CleanNestFormatting.memoryBytes(total)
                return NativeMetricReading(
                    values: [percentText, usedText + " / " + totalText],
                    accessibilityValue: CNL10n.format("%@，已用 %@，总计 %@", percentText, usedText, totalText)
                )
            }
            return NativeMetricReading(values: [percentText], accessibilityValue: percentText)
        case .temperature:
            var values: [String] = []
            var accessibility: [String] = []
            if let temperatureCelsius {
                let value = temperatureText(temperatureCelsius, unit: temperatureUnit)
                values.append("CPU " + value)
                accessibility.append(CNL10n.format("CPU 温度 %@", value))
            }
            if let batteryTemperatureCelsius {
                let value = temperatureText(batteryTemperatureCelsius, unit: temperatureUnit)
                values.append(CNL10n.format("电池 %@", value))
                accessibility.append(CNL10n.format("电池温度 %@", value))
            }
            guard !values.isEmpty else {
                let value = CNL10n.string("暂不可用")
                return NativeMetricReading(values: [value], accessibilityValue: value)
            }
            return NativeMetricReading(
                values: values,
                accessibilityValue: accessibility.joined(separator: CNL10n.string("，"))
            )
        case .network:
            guard networkDownloadBytesPerSecond != nil || networkUploadBytesPerSecond != nil else {
                let value = CNL10n.string("暂不可用")
                return NativeMetricReading(values: [value], accessibilityValue: value)
            }
            let download = readableRate(networkDownloadBytesPerSecond)
            let upload = readableRate(networkUploadBytesPerSecond)
            return NativeMetricReading(
                values: ["↓ " + download, "↑ " + upload],
                accessibilityValue: CNL10n.format("下载 %@，上传 %@", download, upload)
            )
        case .disk:
            guard let percent = diskUsedPercent else {
                let value = CNL10n.string("暂不可用")
                return NativeMetricReading(values: [value], accessibilityValue: value)
            }
            let percentText = compactPercent(percent)
            if let free = diskFreeBytes {
                let freeText = CleanNestFormatting.bytes(free)
                return NativeMetricReading(
                    values: [percentText, CNL10n.format("可用 %@", freeText)],
                    accessibilityValue: CNL10n.format("%@，可用 %@", percentText, freeText)
                )
            }
            return NativeMetricReading(values: [percentText], accessibilityValue: percentText)
        case .gpu:
            let renderer = gpuRendererUsage.map { "R " + compactPercent($0) }
            let tiler = gpuTilerUsage.map { "T " + compactPercent($0) }
            let parts = [renderer, tiler].compactMap { $0 }
            let total = compactPercent(gpuUsage)
            let values = [total] + (parts.isEmpty ? [] : [parts.joined(separator: " / ")])
            return NativeMetricReading(
                values: values,
                accessibilityValue: values.joined(separator: CNL10n.string("，"))
            )
        case .fan:
            if fanCount == 0 {
                let value = CNL10n.string("这台 Mac 没有风扇")
                return NativeMetricReading(values: [value], accessibilityValue: value)
            }
            if let fanRPM, fanRPM <= 0 {
                let rpmText = "0 RPM"
                let idleText = CNL10n.string("静音停转")
                return NativeMetricReading(
                    values: [rpmText, idleText],
                    accessibilityValue: CNL10n.format("%@，%@", rpmText, idleText)
                )
            }
            if !fanSpeedsRPM.isEmpty {
                let values = fanSpeedsRPM.enumerated().map {
                    "F\($0.offset + 1) " + String(Int($0.element.rounded())) + " RPM"
                }
                return NativeMetricReading(
                    values: values,
                    accessibilityValue: values.joined(separator: CNL10n.string("，"))
                )
            }
            let value = fanRPM.map { String(Int($0.rounded())) + " RPM" } ?? CNL10n.string("暂不可用")
            return NativeMetricReading(values: [value], accessibilityValue: value)
        case .battery:
            guard let level = batteryLevel else {
                let value = CNL10n.batteryStatus(batteryStatus ?? "暂不可用")
                return NativeMetricReading(values: [value], accessibilityValue: value)
            }
            let time = batteryTimeRemainingMinutes.map {
                String(format: "%d:%02d", $0 / 60, $0 % 60)
            }
            let values = [compactPercent(level), batteryStatus.map { CNL10n.batteryStatus($0) }, time].compactMap { $0 }
            return NativeMetricReading(
                values: values,
                accessibilityValue: values.joined(separator: CNL10n.string("，"))
            )
        }
    }

    func sourceDescription(_ metric: MenuBarMetric) -> String {
        let stale = Date().timeIntervalSince(sampledAt) > 6 ? CNL10n.string(" · 样本已过期") : ""
        let source: String
        switch metric {
        case .cpu:
            let parts = [
                cpuUserPercent.map { CNL10n.format("用户 %@", compactPercent($0)) },
                cpuSystemPercent.map { CNL10n.format("系统 %@", compactPercent($0)) },
                cpuIdlePercent.map { CNL10n.format("空闲 %@", compactPercent($0)) }
            ].compactMap { $0 }
            source = parts.isEmpty ? CNL10n.string("电脑当前运算繁忙度") : parts.joined(separator: " · ")
        case .memory:
            let pressure: String
            switch memoryPressureLevel {
            case .normal: pressure = CNL10n.string("压力正常")
            case .warning: pressure = CNL10n.string("压力警告")
            case .critical: pressure = CNL10n.string("压力严重")
            case .unknown: pressure = CNL10n.string("压力未知")
            }
            source = CNL10n.string("系统内存") + " · " + pressure
        case .temperature:
            var sources: [String] = []
            if temperatureCelsius != nil {
                sources.append(CNL10n.string(temperatureSource ?? "芯片核心温度"))
            }
            if batteryTemperatureCelsius != nil {
                sources.append(CNL10n.string(batteryTemperatureSource ?? "内置电池温度"))
            }
            switch thermalState {
            case .fair: sources.append(CNL10n.string("机身略温热"))
            case .serious: sources.append(CNL10n.string("机身发热偏高"))
            case .critical: sources.append(CNL10n.string("过热降频保护中"))
            case .nominal, .unknown: break
            }
            source = sources.isEmpty ? CNL10n.string("未读取到温度传感器") : sources.joined(separator: " · ")
        case .network:
            if let networkInterfaceName {
                let interfaces = networkInterfaceName.components(separatedBy: " + ")
                source = interfaces.count > 1
                    ? CNL10n.format("%@ 个网络连接合计", String(describing: interfaces.count))
                    : CNL10n.format("%@ · 当前联网通道", networkInterfaceName)
            } else {
                source = CNL10n.string("当前未连接活跃网络")
            }
        case .disk:
            let read = diskReadBytesPerSecond.map { CNL10n.format("读 %@", readableRate($0)) }
            let write = diskWriteBytesPerSecond.map { CNL10n.format("写 %@", readableRate($0)) }
            let throughput = [read, write].compactMap { $0 }.joined(separator: " · ")
            source = throughput.isEmpty
                ? CNL10n.string("系统盘剩余与已用空间")
                : CNL10n.format("系统盘 · %@", throughput)
        case .gpu:
            source = CNL10n.string("画面渲染与图形负载")
        case .fan:
            if fanCount == 0 {
                source = CNL10n.string("无风扇静音机型（被动散热）")
            } else if let fanCount {
                if let fanRPM, fanRPM <= 0 {
                    source = CNL10n.format("%@ 个散热风扇 · 低负载静音停转", String(describing: fanCount))
                } else {
                    let load = fanLoadPercent.map { CNL10n.format(" · 约 %@ 最大转速", compactPercent($0)) } ?? ""
                    source = CNL10n.format("%@ 个散热风扇", String(describing: fanCount)) + load
                }
            } else {
                source = CNL10n.string("未检测到散热风扇转速")
            }
        case .battery:
            source = CNL10n.batteryStatus(batteryStatus ?? "台式 Mac 无内置电池")
        }
        return source + stale
    }

    private func compactPercent(_ value: Double?) -> String {
        value.map { String(Int($0.rounded())) + "%" } ?? "—"
    }

    private func compactRate(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        if value >= 1_000_000_000 { return String(format: "%.1fG", value / 1_000_000_000) }
        if value >= 1_000_000 { return String(format: "%.1fM", value / 1_000_000) }
        if value >= 1_000 { return String(format: "%.0fK", value / 1_000) }
        return String(Int(max(0, value))) + "B"
    }

    private func compactRatePerSecond(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        let clamped = max(0, value)
        if clamped >= 1_000_000_000 { return String(format: "%.1fG/s", clamped / 1_000_000_000) }
        if clamped >= 100_000_000 { return String(format: "%.0fM/s", clamped / 1_000_000) }
        if clamped >= 1_000_000 { return String(format: "%.1fM/s", clamped / 1_000_000) }
        if clamped >= 1_000 { return String(format: "%.0fK/s", clamped / 1_000) }
        return String(Int(clamped)) + "B/s"
    }

    private func compactTemperature(_ unit: MenuBarTemperatureUnit) -> String {
        guard let value = temperatureCelsius ?? batteryTemperatureCelsius else { return "—" }
        let converted = unit == .celsius ? value : value * 9 / 5 + 32
        return String(Int(converted.rounded())) + "°"
    }

    private func temperatureText(_ value: Double, unit: MenuBarTemperatureUnit) -> String {
        let converted = unit == .celsius ? value : value * 9 / 5 + 32
        let suffix = unit == .celsius ? "°C" : "°F"
        return String(format: "%.1f", converted) + suffix
    }

    private func readableRate(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        return CleanNestFormatting.bytes(Int64(max(0, value))) + "/s"
    }
}

struct NativeMetricReadingView: View {
    let reading: NativeMetricReading
    var font: Font
    var spacing: CGFloat = 7

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: spacing) {
                ForEach(reading.values.indices, id: \.self) { index in
                    if index > 0 {
                        Text("·")
                            .font(font)
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    Text(reading.values[index])
                        .font(font)
                        .monospacedDigit()
                        .fixedSize(horizontal: true, vertical: false)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                ForEach(reading.values.indices, id: \.self) { index in
                    Text(reading.values[index])
                        .font(font)
                        .monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reading.accessibilityValue)
    }
}

enum MenuBarPopoverFocusTarget: Hashable {
    case metric(MenuBarMetric)
    case runtimeGuard
}

@MainActor
final class MenuBarPopoverViewModel: ObservableObject {
    @Published var focusTarget: MenuBarPopoverFocusTarget

    var focusedMetric: MenuBarMetric? {
        if case .metric(let m) = focusTarget { return m }
        return nil
    }

    init(focusTarget: MenuBarPopoverFocusTarget = .metric(.cpu)) {
        self.focusTarget = focusTarget
    }
}

@MainActor
final class MenuBarMonitorController: NSObject, NSPopoverDelegate {
    private struct CellRenderSpec: Equatable {
        let metric: MenuBarMetric
        let style: MenuBarMetricStyle
        let presentationMode: MenuBarPresentationMode
        let primaryText: String
        let uploadText: String
        let downloadText: String
        let secondaryLabel: String
        let healthLevel: NativeMetricHealthLevel
        let loadFractionRounded: Int?
        let sparklineQuantized: [Int]
    }

    private struct UnifiedRenderKey: Equatable {
        let specs: [CellRenderSpec]
        let guardAlertCount: Int
        let isDarkBar: Bool
    }

    private struct IndividualRenderKey: Equatable {
        let spec: CellRenderSpec
        let isDarkBar: Bool
    }

    private weak var store: AppStore?
    private var unifiedStatusItem: NSStatusItem?
    private var currentUnifiedLayout: MenuBarUnifiedStripLayout?
    private var currentUnifiedGuardOriginX: Double?
    private var currentUnifiedGuardWidth: Double = 0
    private var lastUnifiedRenderKey: UnifiedRenderKey?
    private var guardStatusItem: NSStatusItem?
    private var lastGuardIndividualCount: Int = 0
    private var statusItems: [MenuBarMetric: NSStatusItem] = [:]
    private var lastIndividualRenderKeys: [MenuBarMetric: IndividualRenderKey] = [:]
    private var cancellables = Set<AnyCancellable>()
    private let popover = NSPopover()
    private let popoverViewModel = MenuBarPopoverViewModel()
    private weak var activePopoverAnchorButton: NSStatusBarButton?
    private var lastMetricOrder: [MenuBarMetric] = []
    private var hotKeyController: GlobalHotKeyController?

    func connect(store: AppStore) {
        guard self.store !== store else { return }
        self.store = store
        cancellables.removeAll()
        if hotKeyController == nil {
            hotKeyController = GlobalHotKeyController { [weak self] in
                self?.togglePopover()
            }
        }

        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentSize = NSSize(width: 400, height: 736)
        popover.appearance = CNSurfaceTokens.resolvedNSAppearance(for: store.appearancePreference, skin: store.effectiveVisualSkin)

        store.$appearancePreference
            .receive(on: RunLoop.main)
            .sink { [weak self, weak store] pref in
                guard let self, let store else { return }
                self.popover.appearance = CNSurfaceTokens.resolvedNSAppearance(for: pref, skin: store.effectiveVisualSkin)
            }
            .store(in: &cancellables)

        Publishers.CombineLatest4(
            store.$preferredVisualSkin,
            store.$isCosmicPreviewActive,
            store.$proLicenseOverview,
            store.$forcedVisualSkinOverride
        )
        .receive(on: RunLoop.main)
        .sink { [weak self, weak store] _, _, _, _ in
            guard let self, let store else { return }
            self.popover.appearance = CNSurfaceTokens.resolvedNSAppearance(for: store.appearancePreference, skin: store.effectiveVisualSkin)
        }
        .store(in: &cancellables)

        store.$menuBarConfiguration
            .receive(on: RunLoop.main)
            .sink { [weak self] configuration in
                self?.syncHotKey(configuration: configuration)
            }
            .store(in: &cancellables)

        Publishers.CombineLatest3(
            store.$menuBarConfiguration,
            store.nativeMonitorSamplePublisher,
            store.$runtimeGuardSummary
        )
        .receive(on: RunLoop.main)
        .sink { [weak self, weak store] configuration, sample, _ in
            self?.updateStatusItems(
                configuration: configuration,
                sample: sample,
                history: store?.nativeMonitorHistory ?? []
            )
        }
        .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self, weak store] _ in
                guard let store else { return }
                self?.lastUnifiedRenderKey = nil
                self?.lastGuardIndividualCount = 0
                self?.lastIndividualRenderKeys.removeAll(keepingCapacity: true)
                self?.updateStatusItems(
                    configuration: store.menuBarConfiguration,
                    sample: store.nativeMonitorSample,
                    history: store.nativeMonitorHistory
                )
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .cleanNestSystemUIReloaded)
            .receive(on: RunLoop.main)
            .sink { [weak self, weak store] _ in
                guard let self, let store else { return }
                self.popover.performClose(nil)
                self.lastUnifiedRenderKey = nil
                self.lastGuardIndividualCount = 0
                self.lastIndividualRenderKeys.removeAll(keepingCapacity: true)
                for item in self.statusItems.values {
                    item.isVisible = true
                }
                self.updateStatusItems(
                    configuration: store.menuBarConfiguration,
                    sample: store.nativeMonitorSample,
                    history: store.nativeMonitorHistory
                )
            }
            .store(in: &cancellables)
    }

    private func syncHotKey(configuration: MenuBarMonitorConfiguration) {
        let hotKeyStatus = hotKeyController?.setEnabled(
            configuration.isEnabled && configuration.globalHotKeyEnabled
        ) ?? OSStatus(eventNotHandledErr)
        let message: String
        if !configuration.globalHotKeyEnabled {
            message = "全局快捷键已关闭。"
        } else if hotKeyStatus == noErr {
            message = "⌘⌥M 已由 macOS 注册，不需要辅助功能权限。"
        } else {
            message = CNL10n.format("⌘⌥M 注册失败（系统状态 %@），可能已被其他 App 占用。", String(describing: hotKeyStatus))
        }
        DispatchQueue.main.async { [weak self] in
            self?.store?.setGlobalHotKeyDiagnostic(message)
        }
    }

    private func updateStatusItems(
        configuration: MenuBarMonitorConfiguration,
        sample: NativeMonitorSample?,
        history: [NativeMonitorSample]
    ) {
        guard configuration.isEnabled else {
            removeAllStatusItems()
            return
        }

        let availableOrder = configuration.metrics.compactMap { preference -> MenuBarMetric? in
            guard preference.isEnabled, sample?.isAvailable(preference.metric) == true else { return nil }
            return preference.metric
        }
        let idleHiddenMetrics: [MenuBarMetric]
        let activeCandidatesOrder: [MenuBarMetric]
        if let sample, configuration.autoHideIdleMetrics {
            let candidateList = availableOrder.filter {
                !sample.shouldAutoHideWhenIdle($0, thresholds: configuration.alertThresholds)
            }
            if candidateList.isEmpty, let fallback = availableOrder.first {
                activeCandidatesOrder = [fallback]
                idleHiddenMetrics = Array(availableOrder.dropFirst())
            } else {
                activeCandidatesOrder = candidateList
                let activeSet = Set(candidateList)
                idleHiddenMetrics = availableOrder.filter { !activeSet.contains($0) }
            }
        } else {
            activeCandidatesOrder = availableOrder
            idleHiddenMetrics = []
        }

        let rawBudget = automaticWidthBudget(groupingMode: configuration.groupingMode)
        let guardAlertReserve: CGFloat = (store?.effectiveOrphanMCPCount ?? 0) + (store?.effectiveLANExposedPortCount ?? 0) > 0 ? 44 : 0
        let budget = max(60, rawBudget - guardAlertReserve)
        let widthSelection: MenuBarWidthSelection
        if let sample {
            let candidates = activeCandidatesOrder.map { metric in
                MenuBarWidthCandidate(
                    metric: metric,
                    width: estimatedStatusItemWidth(
                        metric: metric,
                        sample: sample,
                        configuration: configuration
                    ),
                    healthLevel: sample.healthLevel(
                        for: metric,
                        thresholds: configuration.alertThresholds
                    )
                )
            }
            widthSelection = MenuBarWidthPolicy.select(
                candidates: candidates,
                budget: budget,
                preferredMetric: configuration.compactMetric
            )
        } else {
            widthSelection = MenuBarWidthSelection(
                visible: [],
                collapsed: activeCandidatesOrder,
                usedWidth: 0,
                budget: budget
            )
        }

        let desiredOrder = widthSelection.visible
        switch configuration.groupingMode {
        case .unified:
            removeIndividualStatusItems()
            updateUnifiedStatusItem(
                desiredOrder: desiredOrder,
                configuration: configuration,
                sample: sample,
                history: history
            )
        case .individual:
            removeUnifiedStatusItem()
            updateIndividualStatusItems(
                desiredOrder: desiredOrder,
                configuration: configuration,
                sample: sample,
                history: history
            )
        }

        let actualUsedWidth = configuration.groupingMode == .unified
            ? (currentUnifiedLayout?.totalWidth ?? widthSelection.usedWidth)
            : widthSelection.usedWidth

        DispatchQueue.main.async { [weak self] in
            self?.publishVisibilityDiagnostic(
                configuration: configuration,
                order: desiredOrder,
                collapsed: widthSelection.collapsed,
                idleHidden: idleHiddenMetrics,
                usedWidth: actualUsedWidth,
                budget: widthSelection.budget
            )
        }
    }

    private func updateUnifiedStatusItem(
        desiredOrder: [MenuBarMetric],
        configuration: MenuBarMonitorConfiguration,
        sample: NativeMonitorSample?,
        history: [NativeMonitorSample]
    ) {
        guard let sample, !desiredOrder.isEmpty else {
            removeUnifiedStatusItem()
            return
        }

        let item = unifiedStatusItem ?? makeUnifiedStatusItem()
        guard let button = item.button else { return }

        button.target = self
        button.action = #selector(statusItemPressed(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        let guardAlertCount: Int = {
            guard configuration.showRuntimeGuardBadge, let store else { return 0 }
            return store.effectiveOrphanMCPCount + store.effectiveLANExposedPortCount
        }()

        if configuration.presentationMode == .separate {
            var segments = desiredOrder.map { metric -> (metric: MenuBarMetric?, text: String, width: Double) in
                let health = sample.healthLevel(for: metric, thresholds: configuration.alertThresholds)
                let part = sample.menuBarValue(
                    metric,
                    temperatureUnit: configuration.temperatureUnit,
                    diskDisplayMode: configuration.diskDisplayMode
                ) + (health.menuBarMarker.isEmpty ? "" : " " + health.menuBarMarker)
                let w = (part as NSString).size(
                    withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)]
                ).width
                return (metric, part, Double(ceil(w) + 6))
            }
            let layout = MenuBarUnifiedStripLayout(
                metrics: segments.compactMap { entry in
                    entry.metric.map { ($0, entry.width) }
                },
                horizontalPadding: 4,
                interItemSpacing: 8
            )
            currentUnifiedLayout = layout
            if guardAlertCount > 0 {
                let guardText = CNL10n.string("守卫") + " " + String(guardAlertCount) + " !"
                let gw = (guardText as NSString).size(
                    withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)]
                ).width
                currentUnifiedGuardOriginX = layout.totalWidth
                currentUnifiedGuardWidth = Double(ceil(gw) + 8)
                segments.append((nil, guardText, currentUnifiedGuardWidth))
            } else {
                currentUnifiedGuardOriginX = nil
                currentUnifiedGuardWidth = 0
            }
            let combinedTitle = segments.map(\.text).joined(separator: "  ·  ")
            let worstHealth = max(
                desiredOrder.map { sample.healthLevel(for: $0, thresholds: configuration.alertThresholds) }.max() ?? .normal,
                guardAlertCount > 0 ? .warning : .normal
            )
            lastUnifiedRenderKey = nil
            item.length = NSStatusItem.variableLength
            button.image = nil
            button.imagePosition = .noImage
            button.attributedTitle = NSAttributedString(
                string: combinedTitle,
                attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
                    .foregroundColor: worstHealth.highlightNSColor ?? NSColor.labelColor
                ]
            )
        } else {
            let specs = desiredOrder.map {
                buildCellRenderSpec(
                    metric: $0,
                    configuration: configuration,
                    sample: sample,
                    history: history
                )
            }
            let metricsWithWidth = specs.map { spec in
                (metric: spec.metric, width: Double(cellWidth(for: spec, unified: true)))
            }
            let layout = MenuBarUnifiedStripLayout(
                metrics: metricsWithWidth,
                horizontalPadding: 3,
                interItemSpacing: 5
            )
            currentUnifiedLayout = layout
            if guardAlertCount > 0 {
                currentUnifiedGuardOriginX = layout.totalWidth + 2
                currentUnifiedGuardWidth = 36
            } else {
                currentUnifiedGuardOriginX = nil
                currentUnifiedGuardWidth = 0
            }
            let isDarkBar = isDarkMenuBar(button: button)
            let renderKey = UnifiedRenderKey(
                specs: specs,
                guardAlertCount: guardAlertCount,
                isDarkBar: isDarkBar
            )
            if lastUnifiedRenderKey != renderKey || button.image == nil {
                lastUnifiedRenderKey = renderKey
                let image = renderUnifiedStripImage(
                    specs: specs,
                    layout: layout,
                    guardAlertCount: guardAlertCount,
                    isDarkBar: isDarkBar
                )
                let width = image.size.width + 2
                if item.length != width { item.length = width }
                if !button.title.isEmpty { button.title = "" }
                if button.imagePosition != .imageOnly { button.imagePosition = .imageOnly }
                button.image = image
            }
        }

        let summaryLines = desiredOrder.map { metric in
            let detail = sample.detailedValue(
                metric,
                temperatureUnit: configuration.temperatureUnit
            )
            return metric.displayName + " · " + detail
        }
        button.toolTip = summaryLines.joined(separator: "\n")
            + "\n" + CNL10n.string("左键查看单项详情 · 右键快速调整菜单栏样式")
        button.setAccessibilityLabel(
            CNL10n.string("CleanNest 实时监测") + CNL10n.string("，")
                + summaryLines.joined(separator: CNL10n.string("；"))
        )
    }

    private func updateIndividualStatusItems(
        desiredOrder: [MenuBarMetric],
        configuration: MenuBarMonitorConfiguration,
        sample: NativeMonitorSample?,
        history: [NativeMonitorSample]
    ) {
        let desired = Set(desiredOrder)
        if desiredOrder != lastMetricOrder {
            let survivingPreviousOrder = lastMetricOrder.filter { desired.contains($0) }
            let needsFullRebuild = survivingPreviousOrder != desiredOrder
            if needsFullRebuild {
                removeIndividualStatusItems()
            } else {
                for metric in statusItems.keys where !desired.contains(metric) {
                    removeStatusItem(metric)
                }
            }
            lastMetricOrder = desiredOrder
        }
        for metric in statusItems.keys where !desired.contains(metric) {
            removeStatusItem(metric)
        }

        for metric in desiredOrder.reversed() {
            let item = statusItems[metric] ?? makeStatusItem(metric)
            guard let button = item.button, let sample else { continue }
            let preference = configuration.preference(for: metric)
            let healthLevel = sample.healthLevel(
                for: metric,
                thresholds: configuration.alertThresholds
            )
            let healthSummary = sample.healthSummary(
                metric,
                thresholds: configuration.alertThresholds
            ).map(CNL10n.string)
            let healthReason = sample.healthAssessment(
                for: metric,
                thresholds: configuration.alertThresholds
            ).flatMap { $0.level == .normal ? nil : $0.reason }
            let detailedValue = sample.detailedValue(
                metric,
                temperatureUnit: configuration.temperatureUnit
            )
            button.target = self
            button.action = #selector(statusItemPressed(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = metric.displayName + " · " + detailedValue
                + (healthSummary.map { "\n" + $0 } ?? "")
                + (healthReason.map { "\n" + $0 } ?? "")
                + "\n" + sample.sourceDescription(metric)
            button.setAccessibilityLabel(
                metric.displayName + " " + detailedValue
                    + (healthSummary.map { CNL10n.string("，") + $0 } ?? "")
                    + (healthReason.map { CNL10n.string("，") + $0 } ?? "")
            )

            if preference.style == .text && configuration.presentationMode == .separate {
                let title = sample.menuBarValue(
                    metric,
                    temperatureUnit: configuration.temperatureUnit,
                    diskDisplayMode: configuration.diskDisplayMode
                ) + (healthLevel.menuBarMarker.isEmpty ? "" : " " + healthLevel.menuBarMarker)
                lastIndividualRenderKeys.removeValue(forKey: metric)
                item.length = NSStatusItem.variableLength
                button.image = nil
                button.imagePosition = .noImage
                button.attributedTitle = NSAttributedString(
                    string: title,
                    attributes: [
                        .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
                        .foregroundColor: healthLevel.highlightNSColor ?? NSColor.labelColor
                    ]
                )
            } else {
                let spec = buildCellRenderSpec(
                    metric: metric,
                    configuration: configuration,
                    sample: sample,
                    history: history
                )
                let isDarkBar = isDarkMenuBar(button: button)
                let renderKey = IndividualRenderKey(spec: spec, isDarkBar: isDarkBar)
                if lastIndividualRenderKeys[metric] != renderKey || button.image == nil {
                    lastIndividualRenderKeys[metric] = renderKey
                    let width = cellWidth(for: spec, unified: false)
                    let usesTemplate = spec.healthLevel == .normal
                    let image = NSImage(size: NSSize(width: width, height: 22), flipped: false) { rect in
                        self.drawMetricCell(
                            in: rect,
                            spec: spec,
                            usesTemplate: usesTemplate,
                            isDarkBar: isDarkBar
                        )
                        return true
                    }
                    image.isTemplate = usesTemplate
                    item.length = image.size.width + 3
                    button.title = ""
                    button.attributedTitle = NSAttributedString(string: "")
                    button.imagePosition = .imageOnly
                    button.image = image
                }
            }
        }
        updateIndividualGuardItem(configuration: configuration)
    }

    private func buildCellRenderSpec(
        metric: MenuBarMetric,
        configuration: MenuBarMonitorConfiguration,
        sample: NativeMonitorSample,
        history: [NativeMonitorSample]
    ) -> CellRenderSpec {
        let preference = configuration.preference(for: metric)
        let health = sample.healthLevel(
            for: metric,
            thresholds: configuration.alertThresholds
        )
        let topValue = sample.compactTopValue(
            metric,
            temperatureUnit: configuration.temperatureUnit,
            diskDisplayMode: configuration.diskDisplayMode
        )
        let netRates = metric == .network
            ? sample.compactNetworkRateTexts()
            : (upload: "", download: "")
        let loadFraction: Int?
        if configuration.showLoadMicroBars,
           preference.style == .text,
           configuration.presentationMode == .compact,
           let fraction = sample.normalizedLoadFraction(for: metric) {
            loadFraction = Int((fraction * 100).rounded())
        } else {
            loadFraction = nil
        }
        let sparklineQuantized: [Int]
        if preference.style == .graph {
            let values = Array(history.compactMap { $0.value(for: metric) }.suffix(36))
            let lower = metric.normalizedGraphRange?.lowerBound ?? values.min() ?? 0
            let upperCandidate = metric.normalizedGraphRange?.upperBound ?? values.max() ?? 1
            let upper = upperCandidate > lower ? upperCandidate : lower + 1
            sparklineQuantized = values.map {
                Int((min(1, max(0, ($0 - lower) / (upper - lower))) * 100).rounded())
            }
        } else {
            sparklineQuantized = []
        }
        return CellRenderSpec(
            metric: metric,
            style: preference.style,
            presentationMode: configuration.presentationMode,
            primaryText: topValue,
            uploadText: netRates.upload,
            downloadText: netRates.download,
            secondaryLabel: metric.compactLabel,
            healthLevel: health,
            loadFractionRounded: loadFraction,
            sparklineQuantized: sparklineQuantized
        )
    }

    private func isDarkMenuBar(button: NSStatusBarButton) -> Bool {
        button.effectiveAppearance.bestMatch(
            from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight]
        ).map { $0 == .darkAqua || $0 == .vibrantDark } ?? true
    }

    private func automaticWidthBudget(groupingMode: MenuBarGroupingMode) -> Double {
        let screenWidth = (NSApp.keyWindow?.screen ?? NSScreen.main)?.visibleFrame.width ?? 1_440
        let multiplier = groupingMode == .unified ? 0.27 : 0.24
        return min(480, max(220, Double(screenWidth) * multiplier))
    }

    private func estimatedStatusItemWidth(
        metric: MenuBarMetric,
        sample: NativeMonitorSample,
        configuration: MenuBarMonitorConfiguration
    ) -> Double {
        let preference = configuration.preference(for: metric)
        let isUnified = configuration.groupingMode == .unified
        if preference.style == .text && configuration.presentationMode == .separate {
            let title = sample.menuBarValue(
                metric,
                temperatureUnit: configuration.temperatureUnit,
                diskDisplayMode: configuration.diskDisplayMode
            )
            let width = (title as NSString).size(
                withAttributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
                ]
            ).width
            return Double(ceil(width) + (isUnified ? 12 : 16))
        }
        let spec = buildCellRenderSpec(
            metric: metric,
            configuration: configuration,
            sample: sample,
            history: []
        )
        let base = Double(cellWidth(for: spec, unified: isUnified))
        return isUnified ? base + 5 : base + 4
    }

    private func cellWidth(for spec: CellRenderSpec, unified: Bool) -> CGFloat {
        switch spec.style {
        case .graph:
            return spec.presentationMode == .compact ? 36 : 34
        case .text:
            if spec.metric == .network && spec.presentationMode == .compact {
                let rateFont = NSFont.monospacedDigitSystemFont(ofSize: 8.4, weight: .semibold)
                let maxRateWidth = max(
                    (spec.uploadText as NSString).size(withAttributes: [.font: rateFont]).width,
                    (spec.downloadText as NSString).size(withAttributes: [.font: rateFont]).width
                )
                let minSlot: CGFloat = unified ? 46 : 48
                return max(minSlot, ceil(maxRateWidth + 13))
            }
            let displayedLabel = spec.secondaryLabel + spec.healthLevel.menuBarMarker
            let topWidth = (spec.primaryText as NSString).size(
                withAttributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 10.0, weight: .semibold)
                ]
            ).width
            let labelWidth = (displayedLabel as NSString).size(
                withAttributes: [
                    .font: NSFont.systemFont(ofSize: 6.3, weight: .bold),
                    .kern: 0.30
                ]
            ).width
            let minSlot: CGFloat
            switch spec.metric {
            case .disk: minSlot = unified ? 32 : 34
            case .fan: minSlot = unified ? 34 : 36
            case .network: minSlot = unified ? 46 : 48
            default: minSlot = unified ? 29 : 31
            }
            let sidePadding: CGFloat = unified ? 5 : 7
            return max(minSlot, ceil(max(topWidth, labelWidth)) + sidePadding)
        }
    }

    private func renderUnifiedStripImage(
        specs: [CellRenderSpec],
        layout: MenuBarUnifiedStripLayout,
        guardAlertCount: Int,
        isDarkBar: Bool
    ) -> NSImage {
        let usesTemplate = guardAlertCount == 0 && specs.allSatisfy { $0.healthLevel == .normal }
        let extraGuardWidth: CGFloat = guardAlertCount > 0 ? 41 : 0
        let size = NSSize(width: CGFloat(layout.totalWidth) + extraGuardWidth, height: 22)
        let image = NSImage(size: size, flipped: false) { rect in
            let dividerBaseColor = usesTemplate
                ? NSColor.black
                : (isDarkBar ? NSColor.white : NSColor.black)

            for dividerX in layout.dividerPositionsX {
                let alignedX = floor(CGFloat(dividerX) * 2) / 2
                let tick = NSBezierPath(
                    roundedRect: NSRect(x: alignedX - 0.35, y: 5.0, width: 0.7, height: 12.0),
                    xRadius: 0.35,
                    yRadius: 0.35
                )
                dividerBaseColor.withAlphaComponent(0.15).setFill()
                tick.fill()
            }

            for (index, spec) in specs.enumerated() where index < layout.segments.count {
                let seg = layout.segments[index]
                let cellRect = NSRect(
                    x: CGFloat(seg.originX),
                    y: 0,
                    width: CGFloat(seg.width),
                    height: rect.height
                )
                self.drawMetricCell(
                    in: cellRect,
                    spec: spec,
                    usesTemplate: usesTemplate,
                    isDarkBar: isDarkBar
                )
            }

            if guardAlertCount > 0 {
                let dividerX = floor(CGFloat(layout.totalWidth) * 2) / 2
                let tick = NSBezierPath(
                    roundedRect: NSRect(x: dividerX - 0.35, y: 5.0, width: 0.7, height: 12.0),
                    xRadius: 0.35,
                    yRadius: 0.35
                )
                dividerBaseColor.withAlphaComponent(0.18).setFill()
                tick.fill()

                let guardRect = NSRect(
                    x: CGFloat(layout.totalWidth) + 2.5,
                    y: 0,
                    width: 36,
                    height: rect.height
                )
                self.drawGuardCell(in: guardRect, count: guardAlertCount)
            }
            return true
        }
        image.isTemplate = usesTemplate
        return image
    }

    private func drawGuardCell(in cellRect: NSRect, count: Int) {
        let centerParagraph = NSMutableParagraphStyle()
        centerParagraph.alignment = .center
        NSColor.systemOrange.setFill()
        NSBezierPath(
            roundedRect: NSRect(
                x: cellRect.minX + 1,
                y: 9.2,
                width: cellRect.width - 2,
                height: 12.0
            ),
            xRadius: 4.0,
            yRadius: 4.0
        ).fill()

        (String(count) as NSString).draw(
            in: NSRect(x: cellRect.minX, y: 9.4, width: cellRect.width, height: 11.8),
            withAttributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 10.0, weight: .bold),
                .foregroundColor: NSColor.white,
                .paragraphStyle: centerParagraph
            ]
        )

        ("GUARD!" as NSString).draw(
            in: NSRect(x: cellRect.minX, y: 1.0, width: cellRect.width, height: 8.0),
            withAttributes: [
                .font: NSFont.systemFont(ofSize: 6.1, weight: .bold),
                .foregroundColor: NSColor.systemOrange,
                .paragraphStyle: centerParagraph,
                .kern: 0.25
            ]
        )
    }

    private func drawMetricCell(
        in cellRect: NSRect,
        spec: CellRenderSpec,
        usesTemplate: Bool,
        isDarkBar: Bool
    ) {
        let baseForeground = usesTemplate
            ? NSColor.black
            : (isDarkBar ? NSColor.white : NSColor.black.withAlphaComponent(0.88))
        let secondaryForeground = baseForeground.withAlphaComponent(0.56)
        let stateColor = spec.healthLevel.highlightNSColor

        if spec.style == .graph {
            drawSparklineCell(
                in: cellRect,
                spec: spec,
                baseForeground: baseForeground,
                secondaryForeground: secondaryForeground,
                stateColor: stateColor
            )
            return
        }

        if spec.metric == .network && spec.presentationMode == .compact {
            drawStackedNetworkCell(
                in: cellRect,
                spec: spec,
                baseForeground: baseForeground
            )
            return
        }

        let centerParagraph = NSMutableParagraphStyle()
        centerParagraph.alignment = .center
        let displayedLabel = spec.secondaryLabel + spec.healthLevel.menuBarMarker
        let hasMicroBar = spec.loadFractionRounded != nil

        if let stateColor {
            stateColor.setFill()
            NSBezierPath(
                roundedRect: NSRect(
                    x: cellRect.minX + 0.5,
                    y: hasMicroBar ? 10.0 : 8.8,
                    width: cellRect.width - 1,
                    height: hasMicroBar ? 11.4 : 12.4
                ),
                xRadius: 4.0,
                yRadius: 4.0
            ).fill()
        }

        let topRect = NSRect(
            x: cellRect.minX,
            y: hasMicroBar ? 9.8 : 9.0,
            width: cellRect.width,
            height: 11.8
        )
        (spec.primaryText as NSString).draw(
            in: topRect,
            withAttributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 10.0, weight: .semibold),
                .foregroundColor: stateColor == nil ? baseForeground : NSColor.white,
                .paragraphStyle: centerParagraph
            ]
        )

        let labelRect = NSRect(
            x: cellRect.minX,
            y: hasMicroBar ? 2.3 : 1.0,
            width: cellRect.width,
            height: 7.6
        )
        (displayedLabel as NSString).draw(
            in: labelRect,
            withAttributes: [
                .font: NSFont.systemFont(
                    ofSize: 6.2,
                    weight: spec.healthLevel == .normal ? .semibold : .bold
                ),
                .foregroundColor: stateColor ?? secondaryForeground,
                .paragraphStyle: centerParagraph,
                .kern: 0.30
            ]
        )

        if let fractionInt = spec.loadFractionRounded {
            let fraction = CGFloat(min(100, max(0, fractionInt))) / 100
            let barWidth = max(16, cellRect.width - 6)
            let barX = cellRect.midX - barWidth / 2
            let trackRect = NSRect(x: barX, y: 0.6, width: barWidth, height: 1.5)
            baseForeground.withAlphaComponent(0.17).setFill()
            NSBezierPath(roundedRect: trackRect, xRadius: 0.75, yRadius: 0.75).fill()

            if fraction > 0.01 {
                let fillWidth = max(2.0, barWidth * fraction)
                let fillRect = NSRect(x: barX, y: 0.6, width: fillWidth, height: 1.5)
                (stateColor ?? baseForeground.withAlphaComponent(0.84)).setFill()
                NSBezierPath(roundedRect: fillRect, xRadius: 0.75, yRadius: 0.75).fill()
            }
        }
    }

    private func drawStackedNetworkCell(
        in cellRect: NSRect,
        spec: CellRenderSpec,
        baseForeground: NSColor
    ) {
        let innerRect = cellRect.insetBy(dx: 2.0, dy: 0)
        let rightParagraph = NSMutableParagraphStyle()
        rightParagraph.alignment = .right

        let uploadColor = baseForeground.withAlphaComponent(0.64)
        let downloadColor = baseForeground

        let arrowUpFont = NSFont.systemFont(ofSize: 7.6, weight: .semibold)
        let arrowDownFont = NSFont.systemFont(ofSize: 7.8, weight: .bold)
        let uploadRateFont = NSFont.monospacedDigitSystemFont(ofSize: 8.2, weight: .medium)
        let downloadRateFont = NSFont.monospacedDigitSystemFont(ofSize: 8.6, weight: .semibold)

        ("↑" as NSString).draw(
            at: NSPoint(x: innerRect.minX, y: 11.4),
            withAttributes: [
                .font: arrowUpFont,
                .foregroundColor: uploadColor
            ]
        )
        (spec.uploadText as NSString).draw(
            in: NSRect(x: innerRect.minX + 7, y: 11.0, width: max(12, innerRect.width - 7), height: 10.0),
            withAttributes: [
                .font: uploadRateFont,
                .foregroundColor: uploadColor,
                .paragraphStyle: rightParagraph
            ]
        )

        ("↓" as NSString).draw(
            at: NSPoint(x: innerRect.minX, y: 1.8),
            withAttributes: [
                .font: arrowDownFont,
                .foregroundColor: downloadColor
            ]
        )
        (spec.downloadText as NSString).draw(
            in: NSRect(x: innerRect.minX + 7, y: 1.3, width: max(12, innerRect.width - 7), height: 10.2),
            withAttributes: [
                .font: downloadRateFont,
                .foregroundColor: downloadColor,
                .paragraphStyle: rightParagraph
            ]
        )
    }

    private func drawSparklineCell(
        in cellRect: NSRect,
        spec: CellRenderSpec,
        baseForeground: NSColor,
        secondaryForeground: NSColor,
        stateColor: NSColor?
    ) {
        let hasLabel = spec.presentationMode == .compact
        let graphBottom: CGFloat = hasLabel ? 8.2 : 2.0
        let graphTop: CGFloat = cellRect.height - 1.5
        let points = spec.sparklineQuantized
        if points.count <= 1 {
            (stateColor ?? baseForeground.withAlphaComponent(0.45)).setStroke()
            let line = NSBezierPath()
            line.move(to: NSPoint(x: cellRect.minX + 2, y: (graphBottom + graphTop) / 2))
            line.line(to: NSPoint(x: cellRect.maxX - 2, y: (graphBottom + graphTop) / 2))
            line.lineWidth = 1
            line.stroke()
        } else {
            let path = NSBezierPath()
            for (index, pct) in points.enumerated() {
                let fractionX = CGFloat(index) / CGFloat(max(1, points.count - 1))
                let normalizedY = CGFloat(min(100, max(0, pct))) / 100
                let point = NSPoint(
                    x: cellRect.minX + 1.5 + fractionX * max(1, cellRect.width - 3),
                    y: graphBottom + normalizedY * max(1, graphTop - graphBottom)
                )
                index == 0 ? path.move(to: point) : path.line(to: point)
            }
            (stateColor ?? baseForeground).setStroke()
            path.lineWidth = 1.45
            path.lineJoinStyle = .round
            path.lineCapStyle = .round
            path.stroke()
        }
        if hasLabel {
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            let displayed = spec.secondaryLabel + spec.healthLevel.menuBarMarker
            (displayed as NSString).draw(
                in: NSRect(x: cellRect.minX, y: 0.8, width: cellRect.width, height: 7.4),
                withAttributes: [
                    .font: NSFont.systemFont(
                        ofSize: 6.2,
                        weight: spec.healthLevel == .normal ? .semibold : .bold
                    ),
                    .foregroundColor: stateColor ?? secondaryForeground,
                    .paragraphStyle: paragraph,
                    .kern: 0.30
                ]
            )
        }
    }

    private func makeUnifiedStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "CleanNest.MenuBar.Unified"
        unifiedStatusItem = item
        return item
    }

    private func removeUnifiedStatusItem() {
        lastUnifiedRenderKey = nil
        currentUnifiedLayout = nil
        currentUnifiedGuardOriginX = nil
        currentUnifiedGuardWidth = 0
        guard let item = unifiedStatusItem else { return }
        NSStatusBar.system.removeStatusItem(item)
        unifiedStatusItem = nil
    }

    private func removeGuardStatusItem() {
        lastGuardIndividualCount = 0
        guard let item = guardStatusItem else { return }
        NSStatusBar.system.removeStatusItem(item)
        guardStatusItem = nil
    }

    private func updateIndividualGuardItem(configuration: MenuBarMonitorConfiguration) {
        let count: Int = {
            guard configuration.showRuntimeGuardBadge, let store else { return 0 }
            return store.effectiveOrphanMCPCount + store.effectiveLANExposedPortCount
        }()
        guard count > 0 else {
            removeGuardStatusItem()
            return
        }
        let item = guardStatusItem ?? {
            let created = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            created.autosaveName = "CleanNest.MenuBar.Guard"
            guardStatusItem = created
            return created
        }()
        guard let button = item.button else { return }
        button.target = self
        button.action = #selector(statusItemPressed(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        if lastGuardIndividualCount != count || button.image == nil {
            lastGuardIndividualCount = count
            let image = NSImage(size: NSSize(width: 38, height: 22), flipped: false) { rect in
                self.drawGuardCell(in: rect, count: count)
                return true
            }
            image.isTemplate = false
            item.length = image.size.width + 2
            button.title = ""
            button.imagePosition = .imageOnly
            button.image = image
        }
        button.toolTip = CNL10n.format("运行守卫：发现 %d 项孤儿进程或局域网暴露端口", count)
        button.setAccessibilityLabel(CNL10n.format("运行守卫，%d 项提醒", count))
    }

    private func makeStatusItem(_ metric: MenuBarMetric) -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "CleanNest.MenuBar." + metric.rawValue
        statusItems[metric] = item
        return item
    }

    private func removeStatusItem(_ metric: MenuBarMetric) {
        lastIndividualRenderKeys.removeValue(forKey: metric)
        guard let item = statusItems.removeValue(forKey: metric) else { return }
        NSStatusBar.system.removeStatusItem(item)
    }

    private func removeIndividualStatusItems() {
        removeGuardStatusItem()
        for metric in Array(statusItems.keys) { removeStatusItem(metric) }
        lastIndividualRenderKeys.removeAll(keepingCapacity: true)
        lastMetricOrder = []
    }

    private func removeAllStatusItems() {
        removeUnifiedStatusItem()
        removeIndividualStatusItems()
        popover.performClose(nil)
        popover.contentViewController = nil
        store?.setMenuBarPopoverVisible(false)
    }

    func togglePopover() {
        guard let store else { return }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        let order = store.menuBarConfiguration.metrics.filter(\.isEnabled).map(\.metric)
        let preferred = store.menuBarConfiguration.compactMetric

        if store.menuBarConfiguration.groupingMode == .unified,
           let button = unifiedStatusItem?.button {
            let visibleSegments = currentUnifiedLayout?.segments ?? []
            let metric = visibleSegments.contains(where: { $0.metric == preferred })
                ? preferred
                : (visibleSegments.first?.metric ?? order.first ?? .cpu)
            let anchorRect = anchorRectInUnifiedButton(for: metric, button: button)
            presentOrSwitchPopover(target: .metric(metric), relativeTo: anchorRect, of: button)
            return
        }

        let metric = statusItems[preferred] != nil
            ? preferred
            : (order.first(where: { statusItems[$0] != nil }) ?? .cpu)
        guard let button = statusItems[metric]?.button else {
            store.showMainWindow(selection: .status)
            return
        }
        presentOrSwitchPopover(target: .metric(metric), relativeTo: button.bounds, of: button)
    }

    @objc private func statusItemPressed(_ sender: NSStatusBarButton) {
        guard let store else { return }
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            presentContextMenu(from: sender)
            return
        }

        if sender === guardStatusItem?.button {
            handleTargetClick(target: .runtimeGuard, anchorRect: sender.bounds, button: sender)
            return
        }

        if sender === unifiedStatusItem?.button {
            let localX: Double
            if let event = NSApp.currentEvent {
                localX = Double(sender.convert(event.locationInWindow, from: nil).x)
            } else {
                localX = Double(sender.bounds.midX)
            }
            if let guardX = currentUnifiedGuardOriginX,
               currentUnifiedGuardWidth > 0,
               localX >= guardX - 2 {
                let guardRect = NSRect(
                    x: CGFloat(guardX),
                    y: 0,
                    width: CGFloat(currentUnifiedGuardWidth),
                    height: sender.bounds.height
                )
                handleTargetClick(target: .runtimeGuard, anchorRect: guardRect, button: sender)
                return
            }
            let metric = currentUnifiedLayout?.segment(atX: localX)?.metric
                ?? store.menuBarConfiguration.compactMetric
            let anchorRect = anchorRectInUnifiedButton(for: metric, button: sender)
            handleTargetClick(target: .metric(metric), anchorRect: anchorRect, button: sender)
            return
        }

        guard let metric = statusItems.first(where: { $0.value.button === sender })?.key else { return }
        handleTargetClick(target: .metric(metric), anchorRect: sender.bounds, button: sender)
    }

    private func anchorRectInUnifiedButton(
        for metric: MenuBarMetric,
        button: NSStatusBarButton
    ) -> NSRect {
        guard let segment = currentUnifiedLayout?.segment(for: metric) else {
            return button.bounds
        }
        return NSRect(
            x: CGFloat(segment.originX),
            y: 0,
            width: CGFloat(segment.width),
            height: button.bounds.height
        )
    }

    private func handleTargetClick(
        target: MenuBarPopoverFocusTarget,
        anchorRect: NSRect,
        button: NSStatusBarButton
    ) {
        if popover.isShown,
           activePopoverAnchorButton === button,
           popoverViewModel.focusTarget == target {
            popover.performClose(nil)
            return
        }
        presentOrSwitchPopover(target: target, relativeTo: anchorRect, of: button)
    }

    private func presentOrSwitchPopover(
        target: MenuBarPopoverFocusTarget,
        relativeTo anchorRect: NSRect,
        of sender: NSStatusBarButton
    ) {
        guard let store else { return }
        popoverViewModel.focusTarget = target

        if popover.isShown {
            if activePopoverAnchorButton === sender {
                popover.positioningRect = anchorRect
                popover.contentViewController?.view.window?.makeKey()
                return
            } else {
                popover.performClose(nil)
            }
        }

        activePopoverAnchorButton = sender
        store.setMenuBarPopoverVisible(true)
        popover.appearance = CNSurfaceTokens.resolvedNSAppearance(for: store.appearancePreference, skin: store.effectiveVisualSkin)
        popover.contentViewController = NSHostingController(
            rootView: MenuBarMonitorPopoverHost(
                store: store,
                viewModel: popoverViewModel,
                onClosePopover: { [weak self] in
                    self?.popover.performClose(nil)
                }
            )
        )
        popover.show(relativeTo: anchorRect, of: sender, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func presentContextMenu(from sender: NSStatusBarButton) {
        guard let store else { return }
        let config = store.menuBarConfiguration
        let menu = NSMenu()

        let header = NSMenuItem(
            title: CNL10n.string("CleanNest 实时监测"),
            action: nil,
            keyEquivalent: ""
        )
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        let unifiedItem = NSMenuItem(
            title: CNL10n.string("一体式紧凑条（省刘海空间）"),
            action: #selector(toggleGroupingMode),
            keyEquivalent: ""
        )
        unifiedItem.target = self
        unifiedItem.state = config.groupingMode == .unified ? .on : .off
        menu.addItem(unifiedItem)

        let autoHideItem = NSMenuItem(
            title: CNL10n.string("智能隐藏停转风扇与空置模型"),
            action: #selector(toggleAutoHideIdle),
            keyEquivalent: ""
        )
        autoHideItem.target = self
        autoHideItem.state = config.autoHideIdleMetrics ? .on : .off
        menu.addItem(autoHideItem)

        let microBarItem = NSMenuItem(
            title: CNL10n.string("显示底部负载微条"),
            action: #selector(toggleLoadMicroBars),
            keyEquivalent: ""
        )
        microBarItem.target = self
        microBarItem.state = config.showLoadMicroBars ? .on : .off
        microBarItem.isEnabled = config.presentationMode == .compact
        menu.addItem(microBarItem)

        let diskModeItem = NSMenuItem(
            title: CNL10n.string("SSD 显示剩余可用容量"),
            action: #selector(toggleDiskDisplayMode),
            keyEquivalent: ""
        )
        diskModeItem.target = self
        diskModeItem.state = config.diskDisplayMode == .freeSpace ? .on : .off
        menu.addItem(diskModeItem)

        let guardBadgeItem = NSMenuItem(
            title: CNL10n.string("运行风险守卫角标（孤儿/局域网暴露）"),
            action: #selector(toggleRuntimeGuardBadge),
            keyEquivalent: ""
        )
        guardBadgeItem.target = self
        guardBadgeItem.state = config.showRuntimeGuardBadge ? .on : .off
        menu.addItem(guardBadgeItem)

        menu.addItem(.separator())

        let refreshItem = NSMenuItem(
            title: CNL10n.string("立即刷新样本"),
            action: #selector(refreshSampleFromMenu),
            keyEquivalent: ""
        )
        refreshItem.target = self
        menu.addItem(refreshItem)

        let proCockpitItem = NSMenuItem(
            title: CNL10n.string("打开 Pro 工作台"),
            action: #selector(openProCockpitFromMenu),
            keyEquivalent: ""
        )
        proCockpitItem.target = self
        menu.addItem(proCockpitItem)

        let pendingCount = store.actionablePendingAgentPlans.count
        if pendingCount > 0 {
            let approvalItem = NSMenuItem(
                title: CNL10n.format("审批 AI 优化方案（%d）", pendingCount),
                action: #selector(openAgentApprovalFromMenu),
                keyEquivalent: ""
            )
            approvalItem.target = self
            menu.addItem(approvalItem)
        }

        let statusWindowItem = NSMenuItem(
            title: CNL10n.string("打开系统状态"),
            action: #selector(openSystemStatusFromMenu),
            keyEquivalent: ""
        )
        statusWindowItem.target = self
        menu.addItem(statusWindowItem)

        let settingsItem = NSMenuItem(
            title: CNL10n.string("菜单栏监测设置…"),
            action: #selector(openMenuBarSettingsFromMenu),
            keyEquivalent: ""
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func toggleGroupingMode() {
        guard let store else { return }
        let next: MenuBarGroupingMode = store.menuBarConfiguration.groupingMode == .unified
            ? .individual
            : .unified
        store.setMenuBarGroupingMode(next)
    }

    @objc private func toggleAutoHideIdle() {
        guard let store else { return }
        store.setMenuBarAutoHideIdleMetrics(!store.menuBarConfiguration.autoHideIdleMetrics)
    }

    @objc private func toggleLoadMicroBars() {
        guard let store else { return }
        store.setMenuBarShowLoadMicroBars(!store.menuBarConfiguration.showLoadMicroBars)
    }

    @objc private func toggleDiskDisplayMode() {
        guard let store else { return }
        let next: MenuBarDiskDisplayMode = store.menuBarConfiguration.diskDisplayMode == .freeSpace
            ? .usedPercent
            : .freeSpace
        store.setMenuBarDiskDisplayMode(next)
    }

    @objc private func toggleRuntimeGuardBadge() {
        guard let store else { return }
        store.setMenuBarShowRuntimeGuardBadge(!store.menuBarConfiguration.showRuntimeGuardBadge)
    }

    @objc private func refreshSampleFromMenu() {
        guard let store else { return }
        Task { await store.refreshNativeMonitorNow() }
    }

    @objc private func openProCockpitFromMenu() {
        popover.performClose(nil)
        store?.openProCockpit()
    }

    @objc private func openAgentApprovalFromMenu() {
        popover.performClose(nil)
        store?.openProCockpit(section: .autopilotGuard)
        store?.openAgentApprovalSheet()
    }

    @objc private func openSystemStatusFromMenu() {
        popover.performClose(nil)
        store?.showMainWindow(selection: .status)
    }

    @objc private func openMenuBarSettingsFromMenu() {
        popover.performClose(nil)
        store?.openSettings(.menuBar)
        store?.showMainWindow(selection: .settings)
    }

    func popoverDidClose(_ notification: Notification) {
        activePopoverAnchorButton = nil
        store?.setMenuBarPopoverVisible(false)
        popover.contentViewController = nil
    }

    private func publishVisibilityDiagnostic(
        configuration: MenuBarMonitorConfiguration,
        order: [MenuBarMetric],
        collapsed: [MenuBarMetric],
        idleHidden: [MenuBarMetric],
        usedWidth: Double,
        budget: Double
    ) {
        guard let store else { return }
        let hidden: [MenuBarMetric]
        if configuration.groupingMode == .unified {
            hidden = unifiedStatusItem?.isVisible == false ? order : []
        } else {
            hidden = order.filter { statusItems[$0]?.isVisible == false }
        }
        let idleSuffix = idleHidden.isEmpty
            ? ""
            : CNL10n.format(
                "（已静默收起闲置项：%@）",
                idleHidden.map(\.displayName).joined(separator: "、")
            )

        let quantizedWidth = max(16, Int((usedWidth / 16.0).rounded()) * 16)
        if !hidden.isEmpty {
            store.setMenuBarVisibilityDiagnostic(
                CNL10n.string("macOS 已隐藏 ")
                    + hidden.map(\.displayName).joined(separator: "、")
                    + CNL10n.string("；建议切换为“一体式紧凑条”或开启静息自动折叠。")
            )
        } else if !collapsed.isEmpty {
            store.setMenuBarVisibilityDiagnostic(
                CNL10n.format("自动宽度预算约 %@ pt；已保留异常项和首选项，将 ", String(describing: Int(budget.rounded())))
                    + collapsed.map(\.displayName).joined(separator: "、")
                    + CNL10n.string(" 收进点开后的面板。数值没有被截断。")
                    + idleSuffix
            )
        } else if !store.isMainWindowVisible {
            // Avoid mutating @Published strings on AppStore when the main window is closed
            // and all menu bar items fit comfortably without truncation.
            return
        } else if configuration.groupingMode == .unified && configuration.presentationMode == .compact {
            store.setMenuBarVisibilityDiagnostic(
                CNL10n.format(
                    "一体式紧凑条：%@ 项共占约 %@ pt，远离刘海遮挡。",
                    String(describing: order.count),
                    String(describing: quantizedWidth)
                ) + idleSuffix
            )
        } else if configuration.presentationMode == .compact {
            store.setMenuBarVisibilityDiagnostic(
                CNL10n.format(
                    "%@ 项占用约 %@ pt，均以完整双层数值显示。",
                    String(describing: order.count),
                    String(describing: quantizedWidth)
                ) + idleSuffix
            )
        } else {
            store.setMenuBarVisibilityDiagnostic(
                CNL10n.format("%@ 项已以展开文字显示。", String(describing: order.count)) + idleSuffix
            )
        }
    }
}

private struct MenuBarMonitorPopoverHost: View {
    @ObservedObject var store: AppStore
    let viewModel: MenuBarPopoverViewModel
    let onClosePopover: () -> Void

    var body: some View {
        MenuBarMonitorPopover(
            viewModel: viewModel,
            onClosePopover: onClosePopover
        )
        .environmentObject(store)
        .environment(\.cnVisualSkin, store.effectiveVisualSkin)
        .tint(store.effectiveVisualSkin == .cosmic ? CNSurfaceTokens.cosmicAmberGold : nil)
        // The Cosmic Sovereign skin is a warm-obsidian dark surface; never pair it with light ink.
        .preferredColorScheme(CNSurfaceTokens.resolvedColorScheme(for: store.appearancePreference, skin: store.effectiveVisualSkin))
        // Re-identify the popover root on skin change so every cached token re-resolves instantly.
        .id(store.effectiveVisualSkin)
    }
}

struct MenuBarMonitorPopover: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.cnVisualSkin) private var visualSkin
    @ObservedObject var viewModel: MenuBarPopoverViewModel
    @State private var liveSample: NativeMonitorSample? = nil
    @State private var showingOtherMetrics = false
    @State private var copiedPortNumber: Int? = nil
    let onClosePopover: () -> Void

    private var enabledMetrics: [MenuBarMetric] {
        store.menuBarConfiguration.metrics
            .filter(\.isEnabled)
            .map(\.metric)
    }

    private var hiddenMetrics: [MenuBarMetric] {
        store.menuBarConfiguration.metrics
            .filter { !$0.isEnabled }
            .map(\.metric)
    }

    var body: some View {
        let isDark = (popoverColorScheme == .dark)
        let isClassic = (visualSkin == .classic)
        ZStack {
            // Classic high-contrast solid canvas vs Aurora Obsidian/Porcelain radial glow
            CNSurfaceTokens.resolvedSceneBase(for: popoverColorScheme, skin: visualSkin)
            if visualSkin == .cosmic {
                // Opaque warm-obsidian backplate with a single faint copper key-light (zero cool wash).
                CNSurfaceTokens.cosmicObsidianGlass.opacity(0.97)
                RadialGradient(
                    colors: [
                        CNSurfaceTokens.cosmicAmberGold.opacity(0.10),
                        CNSurfaceTokens.cosmicCopperGlow.opacity(0.04),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.14, y: 0.0),
                    startRadius: 8,
                    endRadius: 270
                )
            } else if !isClassic {
                if isDark {
                    RadialGradient(
                        colors: [
                            CNSurfaceTokens.auroraEmerald(for: .dark).opacity(0.18),
                            CNSurfaceTokens.auroraIce(for: .dark).opacity(0.10),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.14, y: 0.0),
                        startRadius: 8,
                        endRadius: 270
                    )
                    RadialGradient(
                        colors: [
                            CNSurfaceTokens.auroraIndigo(for: .dark).opacity(0.14),
                            CNSurfaceTokens.auroraAmber(for: .dark).opacity(0.05),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.88, y: 0.08),
                        startRadius: 6,
                        endRadius: 220
                    )
                } else {
                    RadialGradient(
                        colors: [
                            CNSurfaceTokens.auroraEmerald(for: .light).opacity(0.12),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.14, y: 0.0),
                        startRadius: 8,
                        endRadius: 250
                    )
                    RadialGradient(
                        colors: [
                            CNSurfaceTokens.auroraIce(for: .light).opacity(0.13),
                            CNSurfaceTokens.auroraAmber(for: .light).opacity(0.06),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.88, y: 0.06),
                        startRadius: 8,
                        endRadius: 240
                    )
                }
                CNStarshipCornerReticles(
                    colorScheme: popoverColorScheme,
                    armLength: 8.5,
                    inset: 7,
                    lineWidth: 1.1
                )
            }

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 11) {
                    CNNestMark(size: 32, castsShadow: false)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("CleanNest 实时监测")
                            .font(.system(size: 14, weight: .semibold))
                            .tracking(-0.2)
                            .foregroundStyle(CNSurfaceTokens.primaryInk(for: popoverColorScheme))
                        Text(store.nativeMonitorDiagnostic)
                            .font(.system(size: 10.5))
                            .foregroundStyle(CNSurfaceTokens.secondaryInk(for: popoverColorScheme))
                            .lineLimit(1)
                    }
                    Spacer()
                    ZStack {
                        Circle()
                            .fill(
                                (store.nativeMonitorIsActive
                                    ? CNSurfaceTokens.auroraEmerald(for: popoverColorScheme)
                                    : CNTheme.warning)
                                .opacity(isDark ? 0.34 : 0.24)
                            )
                            .frame(width: 14, height: 14)
                            .blur(radius: 2.5)
                        Circle()
                            .fill(
                                store.nativeMonitorIsActive
                                    ? CNSurfaceTokens.auroraEmerald(for: popoverColorScheme)
                                    : CNTheme.warning
                            )
                            .frame(width: 7, height: 7)
                    }
                    .accessibilityLabel(store.nativeMonitorIsActive ? "正在采样" : "采样已停止")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)

                CNOpticalDivider()

                if let availableUpdate = store.menuBarAvailableUpdateRelease {
                    menuBarUpdateBanner(release: availableUpdate)
                        .padding(.horizontal, 12)
                        .padding(.top, 10)
                }

                if let pendingPlan = store.actionablePendingAgentPlans.first {
                    Button {
                        onClosePopover()
                        store.openProCockpit(section: .autopilotGuard)
                        store.openAgentApprovalSheet(planID: pendingPlan.id)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.shield.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(CNTheme.warning)
                            Text(CNL10n.format("AI 优化方案待审批（%d）", store.actionablePendingAgentPlans.count))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(CNL10n.string("立即查看"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(CNTheme.accent(for: store.effectiveVisualSkin))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .cnOpticalInnerBlock(cornerRadius: 9, tint: CNTheme.warning)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                }

                if let sample = liveSample ?? store.nativeMonitorSample {
                    ThermalMenuBarPill(sample: sample) {
                        onClosePopover()
                        store.openThermalPowerPanel()
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 10)

                    ProMenuBarTacticalStrip(onClosePopover: onClosePopover)
                        .padding(.horizontal, 12)
                        .padding(.top, 7)

                    ScrollViewReader { scrollProxy in
                        ScrollView {
                            VStack(spacing: 5) {
                                if store.localModelMenuBarEnabled {
                                    localModelQuickCard
                                }
                                VStack(spacing: 3) {
                                    ForEach(enabledMetrics, id: \.self) { metric in
                                        metricRow(metric, sample: sample)
                                            .id(MenuBarPopoverFocusTarget.metric(metric))
                                    }
                                }
                                CNOpticalDivider()
                                    .padding(.top, 10)
                                    .padding(.bottom, 2)
                                runtimeGuardAndPortsSection
                                    .id(MenuBarPopoverFocusTarget.runtimeGuard)
                                CNOpticalDivider().padding(.vertical, 2)
                                topApplicationsSection
                                if !hiddenMetrics.isEmpty {
                                    CNOpticalDivider().padding(.vertical, 2)
                                    Button {
                                        staticUpdate {
                                            showingOtherMetrics.toggle()
                                        }
                                    } label: {
                                        HStack(spacing: 6) {
                                            Text(CNL10n.format("其他本机指标（%d）", hiddenMetrics.count))
                                                .font(.caption.weight(.medium))
                                                .foregroundStyle(CNSurfaceTokens.secondaryInk(for: popoverColorScheme))
                                            Spacer()
                                            Image(systemName: showingOtherMetrics ? "chevron.up" : "chevron.down")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(CNSurfaceTokens.microLabelColor(for: popoverColorScheme))
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    if showingOtherMetrics {
                                        VStack(spacing: 3) {
                                            ForEach(hiddenMetrics, id: \.self) { metric in
                                                metricRow(metric, sample: sample)
                                                    .id(MenuBarPopoverFocusTarget.metric(metric))
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.top, 7)
                            .padding(.bottom, 16)
                        }
                        .overlay(alignment: .bottom) {
                            let fadeBase = CNSurfaceTokens.resolvedSceneBase(for: popoverColorScheme, skin: visualSkin)
                            LinearGradient(
                                stops: [
                                    .init(color: fadeBase.opacity(0.0), location: 0.0),
                                    .init(color: fadeBase.opacity(0.68), location: 0.62),
                                    .init(color: fadeBase.opacity(0.96), location: 1.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .frame(height: 8)
                            .allowsHitTesting(false)
                        }
                        .onAppear {
                            scrollProxy.scrollTo(viewModel.focusTarget, anchor: .center)
                            Task {
                                await store.refreshLocalPortRadar()
                                if store.effectiveOrphanMCPCount > 0
                                    || store.menuBarConfiguration.showRuntimeGuardBadge {
                                    await store.refreshAgentProcessTopology()
                                }
                            }
                        }
                        .onChange(of: viewModel.focusTarget) { _, newTarget in
                            staticUpdate {
                                scrollProxy.scrollTo(newTarget, anchor: .center)
                            }
                        }
                    }
                } else {
                    VStack(spacing: 10) {
                        StaticBusyIndicator()
                        Text("正在读取第一个本机样本…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                CNOpticalDivider()

                HStack(spacing: 8) {
                    Button {
                        onClosePopover()
                        store.showMainWindow(selection: .status)
                    } label: {
                        Label("打开系统状态", systemImage: "waveform.path.ecg")
                    }
                    .cnPrimaryAuroraButton(size: .small)
                    Spacer()
                    Button {
                        onClosePopover()
                        store.openSettings(.menuBar)
                        store.showMainWindow(selection: .settings)
                    } label: {
                        Label("菜单栏设置", systemImage: "slider.horizontal.3")
                    }
                    .cnSecondaryGlassButton(size: .small)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
        }
        .monospacedDigit()
        .frame(width: 400, height: store.menuBarAvailableUpdateRelease != nil ? 792 : 736)
        .onReceive(store.nativeMonitorSamplePublisher) { liveSample = $0 }
    }

    private var updateBannerDetail: String {
        let current = AppMetadata.shortVersion.map { "v\($0)" } ?? ""
        if case .readyToInstall = store.appUpdateDownloadState {
            return CNL10n.string("安装包已验签就绪，点击退出并打开安装器")
        }
        if case .updateAvailable(_, let release) = store.appUpdateState, !current.isEmpty {
            return CNL10n.format("%@ → %@ · 查看更新亮点或立即升级", current, release.tagName)
        }
        return CNL10n.string("查看版本说明和更新选项")
    }

    @Environment(\.colorScheme) private var rawPopoverColorScheme

    private var popoverColorScheme: ColorScheme {
        CNSurfaceTokens.resolvedEffectiveColorScheme(rawPopoverColorScheme, skin: visualSkin)
    }

    private var updateTitaniumTint: Color {
        popoverColorScheme == .dark
            ? Color(red: 0.898, green: 0.725, blue: 0.412)
            : Color(red: 0.584, green: 0.384, blue: 0.125)
    }

    private var updateTitaniumButtonText: Color {
        popoverColorScheme == .dark
            ? Color(red: 0.075, green: 0.071, blue: 0.063)
            : Color(red: 0.996, green: 0.992, blue: 0.984)
    }

    private func menuBarUpdateBanner(release: GitHubReleaseInfo) -> some View {
        HStack(spacing: 8) {
            Button {
                onClosePopover()
                store.openUpdateCheckerFromMenuBar(startDownloadIfIdle: false)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(updateTitaniumTint)
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(CNL10n.format("发现新版本 %@", release.updateDisplayVersion))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(updateBannerDetail)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                onClosePopover()
                store.openUpdateCheckerFromMenuBar(startDownloadIfIdle: release.installerPackage != nil)
            } label: {
                Text(CNL10n.string(release.installerPackage != nil ? "立即更新" : "查看更新"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(updateTitaniumButtonText)
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(updateTitaniumTint, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(CNL10n.string(release.installerPackage != nil ? "立即更新" : "查看更新"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(updateTitaniumTint.opacity(popoverColorScheme == .dark ? 0.14 : 0.10), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(updateTitaniumTint.opacity(0.36), lineWidth: 1)
        )
    }

    private var localModelQuickCard: some View {
        let runtime = store.localModelRuntimeSnapshot.primaryInstance
        let isRunning = runtime != nil || store.localModelDiscoveryPhase == .runningHealthy
        let tint: Color = {
            switch store.localModelDiscoveryPhase {
            case .runningHealthy: return CNTheme.success(for: visualSkin)
            case .runningUnverified: return CNTheme.warning
            case .failed: return CNTheme.danger
            case .discovering: return CNTheme.accent(for: visualSkin)
            case .unknown, .stopped: return .secondary
            }
        }()

        return Button {
            onClosePopover()
            store.showMainWindow(selection: .models)
        } label: {
            HStack(spacing: 10) {
                CNIconTile(symbol: "rectangle.stack.badge.play", tint: tint, size: 28)
                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 6) {
                        Text("本地模型")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                        if !isRunning && store.menuBarConfiguration.autoHideIdleMetrics {
                            Text("已静默收起")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.secondary.opacity(0.12), in: Capsule())
                        }
                    }
                    Text(
                        runtime.map {
                            ($0.primaryModelID ?? $0.platform.displayName)
                                + ($0.primaryAddress.map { " · " + $0 } ?? "")
                        } ?? CNL10n.string("当前无运行中的本机模型服务")
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8.5)
            .cnGlassSurface(.l1Stage, cornerRadius: CNSurfaceTokens.innerBlockRadius, showsShadow: false)
            .overlay {
                if isRunning {
                    RoundedRectangle(cornerRadius: CNSurfaceTokens.innerBlockRadius, style: .continuous)
                        .strokeBorder(tint.opacity(popoverColorScheme == .dark ? 0.34 : 0.24), lineWidth: 0.8)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var runtimeGuardAndPortsSection: some View {
        let orphanCount = store.effectiveOrphanMCPCount
        let lanPortCount = store.effectiveLANExposedPortCount
        let allEntries = store.localPortRadar.entries
        let prioritizedPorts: [ListeningPortEntry] = {
            var seenPorts = Set<Int>()
            let sorted = allEntries.sorted { lhs, rhs in
                if lhs.isExposedToLAN != rhs.isExposedToLAN {
                    return lhs.isExposedToLAN && !rhs.isExposedToLAN
                }
                if lhs.isGitWorktree != rhs.isGitWorktree {
                    return lhs.isGitWorktree && !rhs.isGitWorktree
                }
                if lhs.isCommonDevPort != rhs.isCommonDevPort {
                    return lhs.isCommonDevPort && !rhs.isCommonDevPort
                }
                return lhs.port < rhs.port
            }
            var deduped: [ListeningPortEntry] = []
            for entry in sorted where seenPorts.insert(entry.port).inserted {
                deduped.append(entry)
                if deduped.count >= 5 { break }
            }
            return deduped
        }()
        let isGuardFocused = viewModel.focusTarget == .runtimeGuard

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle((orphanCount + lanPortCount) > 0 ? CNTheme.warning : CNTheme.accent(for: visualSkin))
                Text("运行守卫与活跃端口")
                    .font(.caption.weight(.semibold))
                Spacer()
                Button {
                    onClosePopover()
                    store.showMainWindow(selection: .portRadar)
                } label: {
                    HStack(spacing: 3) {
                        Text(CNL10n.format("%d 端口", store.effectiveListeningPortCount))
                            .font(.caption2.weight(.medium).monospacedDigit())
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .semibold))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 6)

            if orphanCount > 0 {
                Button {
                    onClosePopover()
                    store.showMainWindow(selection: .runtimeProcesses)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(CNTheme.warning)
                        Text(CNL10n.format("发现 %d 个孤儿 MCP / Agent 进程候选", orphanCount))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.primary)
                        Spacer()
                        Text("去回收")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(CNTheme.warning)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6.5)
                    .background(CNTheme.warning.opacity(0.11), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(CNTheme.warning.opacity(0.28), lineWidth: 0.65)
                    )
                }
                .buttonStyle(.plain)
            }

            if prioritizedPorts.isEmpty {
                HStack(spacing: 8) {
                    if store.localPortRadarIsScanning {
                        StaticBusyIndicator().controlSize(.mini)
                        Text("正在读取本机监听端口…")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("当前无活跃的用户态 TCP 监听端口")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            } else {
                VStack(spacing: 1) {
                    ForEach(prioritizedPorts) { entry in
                        HStack(spacing: 7) {
                            Button {
                                onClosePopover()
                                store.openPortRadar(searchQuery: String(entry.port))
                            } label: {
                                HStack(spacing: 7) {
                                    Text(verbatim: ":\(entry.port)")
                                        .font(.caption.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(entry.isExposedToLAN ? CNTheme.warning : CNTheme.accent(for: visualSkin))
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .frame(minWidth: 50, alignment: .leading)

                                    VStack(alignment: .leading, spacing: 1) {
                                        HStack(spacing: 5) {
                                            Text(entry.processName)
                                                .font(.caption.weight(.medium))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            if entry.isExposedToLAN {
                                                Text(verbatim: "0.0.0.0")
                                                    .font(.system(size: 9, weight: .semibold).monospacedDigit())
                                                    .foregroundStyle(CNTheme.warning)
                                                    .padding(.horizontal, 4)
                                                    .padding(.vertical, 0.5)
                                                    .background(CNTheme.warning.opacity(0.14), in: Capsule())
                                            }
                                        }
                                        if let git = entry.gitAttribution {
                                            Text(
                                                git.repoName + (git.branchName.map { " · " + $0 } ?? "")
                                            )
                                            .font(.system(size: 10))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        }
                                    }
                                    Spacer(minLength: 4)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                let urlText = "http://127.0.0.1:\(entry.port)"
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(urlText, forType: .string)
                                copiedPortNumber = entry.port
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                                    if copiedPortNumber == entry.port {
                                        copiedPortNumber = nil
                                    }
                                }
                            } label: {
                                Image(systemName: copiedPortNumber == entry.port ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(copiedPortNumber == entry.port ? CNTheme.success(for: visualSkin) : .secondary)
                                    .frame(width: 22, height: 22)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(CNL10n.string("复制本机回环访问地址"))
                            .accessibilityLabel(CNL10n.string("复制本机回环访问地址"))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4.5)
                    }
                }
                .padding(.vertical, 4)
                .cnGlassSurface(.l1Stage, cornerRadius: CNSurfaceTokens.innerBlockRadius, showsShadow: false)
                .overlay {
                    if isGuardFocused {
                        RoundedRectangle(cornerRadius: CNSurfaceTokens.innerBlockRadius, style: .continuous)
                            .strokeBorder(CNTheme.warning.opacity(0.42), lineWidth: 0.9)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var topApplicationsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "square.stack.3d.up")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(CNTheme.accent)
                Text("实时应用占用")
                    .font(.caption.weight(.semibold))
                Spacer()
                Text("只读")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.10), in: Capsule())
            }
            .padding(.horizontal, 6)

            if store.topCPUApplicationGroups.isEmpty && store.topMemoryApplicationGroups.isEmpty {
                HStack(spacing: 8) {
                    StaticBusyIndicator().controlSize(.mini)
                    Text("正在采样进程 CPU 与内存…")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            } else {
                if !store.topCPUApplicationGroups.isEmpty {
                    topApplicationListCard(
                        title: "CPU 占用前 5",
                        symbol: "cpu",
                        tint: CNTheme.accent,
                        groups: store.topCPUApplicationGroups,
                        sortMode: .cpu
                    )
                }
                if !store.topMemoryApplicationGroups.isEmpty {
                    topApplicationListCard(
                        title: "内存占用前 5",
                        symbol: "memorychip",
                        tint: CNTheme.accentSecondary(for: visualSkin),
                        groups: store.topMemoryApplicationGroups,
                        sortMode: .memory
                    )
                }
            }

            Text("点击应用前往系统状态查看详情与安全退出；菜单栏不直接结束进程。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 6)
        }
        .padding(.vertical, 2)
    }

    private func topApplicationListCard(
        title: String,
        symbol: String,
        tint: Color,
        groups: [MemoryApplicationGroup],
        sortMode: ProcessSortMode
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(tint)
                Text(CNL10n.string(title))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.top, 6)

            VStack(spacing: 1) {
                ForEach(groups) { group in
                    topApplicationRow(group: group, sortMode: sortMode, tint: tint)
                }
            }
            .padding(.bottom, 4)
        }
        .cnGlassSurface(.l1Stage, cornerRadius: CNSurfaceTokens.innerBlockRadius, showsShadow: false)
    }

    private func topApplicationRow(
        group: MemoryApplicationGroup,
        sortMode: ProcessSortMode,
        tint: Color
    ) -> some View {
        let footprint = group.physicalFootprintBytes > 0
            ? group.physicalFootprintBytes
            : group.residentBytes
        let metricValue = sortMode == .cpu
            ? CleanNestFormatting.cpuPercent(group.cpuPercent)
            : CleanNestFormatting.memoryBytes(footprint)

        return Button {
            onClosePopover()
            store.openSystemStatusProcesses(sortMode: sortMode, highlightGroupID: group.id)
        } label: {
            HStack(spacing: 8) {
                popoverAppIcon(for: group)
                Text(group.displayName)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if group.processes.count > 1 {
                    Text("\(group.processes.count)")
                        .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.12), in: Capsule())
                }
                Spacer(minLength: 6)
                Text(metricValue)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(sortMode == .cpu ? tint : .primary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            CNL10n.format("%@，%@，%d 个进程", group.displayName, metricValue, group.processes.count)
        )
        .accessibilityHint("打开系统状态查看进程与安全退出选项")
    }

    @ViewBuilder
    private func popoverAppIcon(for group: MemoryApplicationGroup) -> some View {
        ApplicationIconView(request: .path(group.applicationBundlePath)) { appIcon in
            if let appIcon {
                Image(nsImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 18, height: 18)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            } else {
                let isSystemLike = group.protectedProcessCount == group.processes.count
                    || group.displayName.hasPrefix("com.apple.")
                Image(systemName: isSystemLike ? "gearshape.2.fill" : "terminal.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isSystemLike ? Color.secondary : CNTheme.accent)
                    .frame(width: 18, height: 18)
                    .background(
                        (isSystemLike ? Color.secondary : CNTheme.accent).opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                    )
            }
        }
    }

    private func metricRow(_ metric: MenuBarMetric, sample: NativeMonitorSample) -> some View {
        let healthLevel = sample.healthLevel(
            for: metric,
            thresholds: store.menuBarConfiguration.alertThresholds
        )
        let assessment = sample.healthAssessment(
            for: metric,
            thresholds: store.menuBarConfiguration.alertThresholds
        )
        let isIdleHidden = store.menuBarConfiguration.autoHideIdleMetrics
            && sample.shouldAutoHideWhenIdle(
                metric,
                thresholds: store.menuBarConfiguration.alertThresholds
            )
        let tint = healthLevel.highlightColor ?? metric.tint

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                CNIconTile(symbol: metric.symbol, tint: tint, size: 30)
                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 6) {
                        Text(metric.displayName)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(CNSurfaceTokens.primaryInk(for: popoverColorScheme))
                        if let badgeText = healthLevel.badgeText {
                            StatusPill(
                                text: badgeText,
                                symbol: healthLevel.badgeSymbol,
                                style: healthLevel.badgeStyle
                            )
                            .controlSize(.mini)
                        }
                        if isIdleHidden {
                            Text("已静默收起")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.secondary.opacity(0.12), in: Capsule())
                        }
                        if !sample.isAvailable(metric) {
                            Text("暂不可用")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }

                    NativeMetricReadingView(
                        reading: sample.metricReading(
                            metric,
                            temperatureUnit: store.menuBarConfiguration.temperatureUnit
                        ),
                        font: .system(size: 14, weight: .semibold, design: .rounded),
                        spacing: 6
                    )
                    .monospacedDigit()
                    .foregroundStyle(healthLevel.highlightColor ?? CNSurfaceTokens.primaryInk(for: popoverColorScheme))
                }
                Spacer(minLength: 6)
                MiniTrend(
                    values: store.nativeMonitorHistory.compactMap { $0.value(for: metric) },
                    range: metric.normalizedGraphRange,
                    tint: tint,
                    isAlert: healthLevel != .normal
                )
                .frame(width: 66, height: 28)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(sample.sourceDescription(metric))
                    .font(.system(size: 10.5))
                    .foregroundStyle(CNSurfaceTokens.secondaryInk(for: popoverColorScheme))
                    .fixedSize(horizontal: false, vertical: true)
                if let assessment, assessment.level != .normal {
                    Text(CNL10n.string(assessment.reason))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(tint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.leading, 40)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .cnGlassSurface(.l1Stage, cornerRadius: CNSurfaceTokens.innerBlockRadius, showsShadow: false)
        .overlay {
            if healthLevel != .normal {
                RoundedRectangle(cornerRadius: CNSurfaceTokens.innerBlockRadius, style: .continuous)
                    .strokeBorder(tint.opacity(popoverColorScheme == .dark ? 0.44 : 0.36), lineWidth: 0.9)
                    .allowsHitTesting(false)
            } else if viewModel.focusedMetric == metric {
                RoundedRectangle(cornerRadius: CNSurfaceTokens.innerBlockRadius, style: .continuous)
                    .strokeBorder(
                        (visualSkin == .cosmic ? CNTheme.accent(for: .cosmic) : CNSurfaceTokens.auroraIce(for: popoverColorScheme)).opacity(0.45),
                        lineWidth: 0.9
                    )
                    .allowsHitTesting(false)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct MiniTrend: View {
    let values: [Double]
    let range: ClosedRange<Double>?
    let tint: Color
    var isAlert: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.cnVisualSkin) private var visualSkin

    var body: some View {
        let isDark = (colorScheme == .dark)
        let isCosmic = (visualSkin == .cosmic)
        Canvas { context, size in
            let recent = Array(values.suffix(42))
            // Cosmic: per-metric warm tint ramp (copper → metric amber → champagne); never the cool aurora triad.
            let emerald = isCosmic ? tint.opacity(0.70) : CNSurfaceTokens.auroraEmerald(for: colorScheme)
            let ice = isCosmic ? tint : CNSurfaceTokens.auroraIce(for: colorScheme)
            let indigo = isCosmic ? CNSurfaceTokens.cosmicChampagne : CNSurfaceTokens.auroraIndigo(for: colorScheme)
            let alertColor = tint

            guard recent.count > 1 else {
                var line = Path()
                line.move(to: CGPoint(x: 2, y: size.height * 0.56))
                line.addLine(to: CGPoint(x: size.width - 2, y: size.height * 0.56))
                context.stroke(
                    line,
                    with: .linearGradient(
                        Gradient(colors: isAlert ? [alertColor.opacity(0.35), alertColor.opacity(0.7)] : [emerald.opacity(0.35), ice.opacity(0.6)]),
                        startPoint: .zero,
                        endPoint: CGPoint(x: size.width, y: 0)
                    ),
                    style: StrokeStyle(lineWidth: 1.4, lineCap: .round)
                )
                return
            }

            let lower = range?.lowerBound ?? recent.min() ?? 0
            let upperCandidate = range?.upperBound ?? recent.max() ?? 1
            let upper = upperCandidate > lower ? upperCandidate : lower + 1

            var points: [CGPoint] = []
            points.reserveCapacity(recent.count)
            let padX: CGFloat = 2.0
            let usableW = max(1, size.width - padX * 2)
            let usableH = max(1, size.height - 6.0)
            for (index, value) in recent.enumerated() {
                let x = padX + CGFloat(index) / CGFloat(max(1, recent.count - 1)) * usableW
                let normalized = min(1, max(0, (value - lower) / (upper - lower)))
                let y = size.height - 3.0 - CGFloat(normalized) * usableH
                points.append(CGPoint(x: x, y: y))
            }

            var linePath = Path()
            if let first = points.first {
                linePath.move(to: first)
                if isCosmic && points.count > 2 {
                    // Natural smooth Catmull-Rom flow (no hard triangular saw-tooth corners).
                    for idx in 0..<(points.count - 1) {
                        let p0 = points[max(0, idx - 1)]
                        let p1 = points[idx]
                        let p2 = points[idx + 1]
                        let p3 = points[min(points.count - 1, idx + 2)]
                        let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
                        let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
                        linePath.addCurve(to: p2, control1: c1, control2: c2)
                    }
                } else {
                    for pt in points.dropFirst() {
                        linePath.addLine(to: pt)
                    }
                }
            }

            // Luminous aurora area wash beneath the mini curve
            var areaPath = linePath
            if let last = points.last, let first = points.first {
                areaPath.addLine(to: CGPoint(x: last.x, y: size.height))
                areaPath.addLine(to: CGPoint(x: first.x, y: size.height))
                areaPath.closeSubpath()
            }
            let areaTop = isAlert ? alertColor.opacity(isDark ? 0.28 : 0.20) : ice.opacity(isDark ? 0.26 : 0.18)
            context.fill(
                areaPath,
                with: .linearGradient(
                    Gradient(colors: [areaTop, Color.clear]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )

            let strokeColors = isAlert
                ? [alertColor.opacity(0.75), alertColor]
                : [emerald, ice, indigo]
            let strokeGradient = Gradient(colors: strokeColors)

            // Subtle optical halo under curve in dark mode
            if isDark {
                context.drawLayer { layerCtx in
                    layerCtx.addFilter(.blur(radius: 2.2))
                    layerCtx.stroke(
                        linePath,
                        with: .linearGradient(
                            Gradient(colors: strokeColors.map { $0.opacity(0.50) }),
                            startPoint: .zero,
                            endPoint: CGPoint(x: size.width, y: 0)
                        ),
                        style: StrokeStyle(lineWidth: 3.0, lineCap: .round, lineJoin: .round)
                    )
                }
            }

            context.stroke(
                linePath,
                with: .linearGradient(
                    strokeGradient,
                    startPoint: .zero,
                    endPoint: CGPoint(x: size.width, y: 0)
                ),
                style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round)
            )

            // Crisp luminous endpoint dot
            if let tip = points.last {
                let tipColor = isAlert ? alertColor : indigo
                let haloRect = CGRect(x: tip.x - 3.5, y: tip.y - 3.5, width: 7, height: 7)
                context.fill(Path(ellipseIn: haloRect), with: .color(tipColor.opacity(isDark ? 0.34 : 0.22)))
                let dotRect = CGRect(x: tip.x - 1.8, y: tip.y - 1.8, width: 3.6, height: 3.6)
                context.fill(Path(ellipseIn: dotRect), with: .color(isDark ? Color.white : tipColor))
            }
        }
        .accessibilityHidden(true)
    }
}

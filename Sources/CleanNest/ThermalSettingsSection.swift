import SwiftUI
import CleanNestCore
import CleanNestThermalContract

struct ThermalSettingsSection: View {
    @ObservedObject var store: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var credentialDraft = ""
    @State private var linkedPercent = 40.0
    @State private var fanPercents: [Double] = []
    @State private var curveDraft: [ThermalCurvePoint] = []
    @State private var sample: NativeMonitorSample?
    @State private var windowVisible = false
    @State private var occlusionVisible = false

    private var licensed: Bool { store.thermalLicenseTierKey != "未激活" }
    private var helperEnabled: Bool { store.thermalHelperStatusKey == "已启用" }
    private var confirmedFanCount: Int? {
        sample?.fanCount ?? store.nativeMonitorSample?.fanCount
    }
    private var hasConfirmedFans: Bool {
        guard !store.thermalFanless, let fanCount = confirmedFanCount else { return false }
        return fanCount > 0
    }
    private var writesUnlocked: Bool {
        licensed && helperEnabled && hasConfirmedFans
    }
    private var limits: [ThermalFanHardwareLimit] {
        (sample?.fanLimits ?? []).filter(\.isUsable)
    }
    private var leaseTicks: Bool {
        ThermalMotionPolicy.shouldAnimate(
            windowIsVisible: windowVisible,
            occlusionContainsVisible: occlusionVisible,
            reduceMotion: reduceMotion
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if store.thermalFanless {
                Text(CNL10n.string("这台 Mac 没有风扇。这里只显示温度和功耗，不会安装助手，也不会写入转速。"))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            licenseCard
            helperCard
            if writesUnlocked {
                curveCard
            } else if !store.thermalFanless && !licensed {
                Text(CNL10n.string("激活离线凭证之后，才能安装温控助手并写入转速。"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !store.thermalControlMessage.isEmpty {
                Text(CNL10n.string(store.thermalControlMessage))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(CNL10n.string("温控提示"))
            }
        }
        .background {
            ThermalHostProbe { visible, occlusion in
                if windowVisible != visible { windowVisible = visible }
                if occlusionVisible != occlusion { occlusionVisible = occlusion }
            }
        }
        .onAppear {
            sample = store.nativeMonitorSample
            curveDraft = store.thermalCustomPoints
            linkedPercent = store.thermalManualPercent ?? 40
            store.refreshThermalSettings()
            store.probeThermalHardwareIfNeeded()
        }
        .onReceive(store.nativeMonitorSamplePublisher) { sample = $0 }
    }

    private var licenseCard: some View {
        let canActivate = !credentialDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return SurfaceCard(title: "离线许可", symbol: "checkmark.seal", tint: CNTheme.accent) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(CNL10n.string(licenseHeadline))
                        .font(.system(size: 14, weight: .semibold))
                    Spacer(minLength: 8)
                    StatusPill(
                        text: store.thermalLicenseTierKey,
                        symbol: licensed ? "checkmark.seal.fill" : "seal",
                        style: licensed ? .success : .neutral
                    )
                }
                if !store.thermalLicenseSuffix.isEmpty {
                    HStack(spacing: 12) {
                        Text(CNL10n.format("凭证编号尾号 %@", store.thermalLicenseSuffix))
                            .font(.system(size: 12.5, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Text(CNL10n.format("席位 %d", store.thermalLicenseSeats))
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text(CNL10n.string("把 CN1 凭证粘贴到下面。空格和换行会被去掉，凭证不会离开这台 Mac。"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SecureField(
                    text: $credentialDraft,
                    prompt: Text(CNL10n.string("粘贴 CN1 凭证"))
                        .foregroundStyle(credentialPlaceholderColor)
                ) {
                    Text(CNL10n.string("粘贴 CN1 凭证"))
                }
                .labelsHidden()
                .textFieldStyle(.plain)
                .font(.system(size: 12.5, design: .monospaced))
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    credentialFieldBackground,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(credentialFieldBorder, lineWidth: 1)
                )
                HStack(spacing: 8) {
                    thermalActionButton(
                        title: "激活",
                        prominent: true,
                        disabled: !canActivate
                    ) {
                        if store.activateOfflineLicense(credentialDraft) {
                            credentialDraft = ""
                        }
                    }
                    thermalActionButton(
                        title: "移除本地凭证",
                        prominent: false,
                        disabled: !licensed
                    ) {
                        credentialDraft = ""
                        store.removeOfflineLicense()
                    }
                }
            }
        }
    }

    private var helperCard: some View {
        SurfaceCard(title: "温控助手", symbol: "fan", tint: CNTheme.cyan) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(CNL10n.string(helperHeadline))
                        .font(.system(size: 14, weight: .semibold))
                    Spacer(minLength: 8)
                    StatusPill(
                        text: store.thermalHelperStatusKey,
                        symbol: helperStatusSymbol,
                        style: helperStatusPillStyle
                    )
                }
                Text(CNL10n.string(helperDetail))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if store.thermalHelperStatusKey == "需要批准" {
                    Text(CNL10n.string("请到系统设置的“登录项与扩展”里允许 CleanNest 温控助手。交还系统温控和卸载不需要这项许可。"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    thermalActionButton(
                        title: "打开登录项与扩展",
                        prominent: false,
                        disabled: false
                    ) {
                        store.openThermalHelperApprovalSettings()
                    }
                }
                HStack(spacing: 8) {
                    if hasConfirmedFans && store.thermalHelperStatusKey != "已启用" {
                        thermalActionButton(
                            title: "安装温控助手",
                            prominent: true,
                            disabled: !licensed
                        ) {
                            store.installThermalHelper()
                        }
                    }
                    thermalActionButton(
                        title: "移除温控助手",
                        prominent: false,
                        disabled: false
                    ) {
                        store.removeThermalHelper()
                    }
                    thermalActionButton(
                        title: "交还系统温控",
                        prominent: false,
                        disabled: false
                    ) {
                        _ = store.handBackThermalControl()
                    }
                }
            }
        }
    }

    private var licenseHeadline: String {
        licensed ? "本机离线授权已生效" : "本地离线授权"
    }

    private var helperHeadline: String {
        if store.thermalFanless {
            return "无风扇机型无需安装特权助手"
        }
        switch store.thermalHelperStatusKey {
        case "已启用":
            return "特权风扇控制服务就绪"
        case "需要批准":
            return "等待系统设置批准后台服务"
        default:
            return "按需特权温控守护进程"
        }
    }

    private var helperStatusSymbol: String {
        switch store.thermalHelperStatusKey {
        case "已启用": return "checkmark.circle.fill"
        case "需要批准": return "exclamationmark.triangle.fill"
        default: return "fan"
        }
    }

    private var credentialPlaceholderColor: Color {
        colorScheme == .dark
            ? Color(nsColor: NSColor(srgbRed: 0.68, green: 0.72, blue: 0.79, alpha: 1))
            : Color(nsColor: NSColor(srgbRed: 0.36, green: 0.38, blue: 0.42, alpha: 1))
    }

    private var credentialFieldBackground: Color {
        colorScheme == .dark
            ? Color(nsColor: NSColor(srgbRed: 0.085, green: 0.102, blue: 0.145, alpha: 1))
            : Color.white
    }

    private var credentialFieldBorder: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.24)
            : Color.black.opacity(0.22)
    }

    private func thermalActionButton(
        title: String,
        prominent: Bool,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let isDark = colorScheme == .dark
        let foreground: Color
        let background: Color
        let border: Color
        if disabled {
            foreground = isDark
                ? Color.white.opacity(0.58)
                : Color(nsColor: NSColor(srgbRed: 0.36, green: 0.37, blue: 0.40, alpha: 1))
            background = isDark
                ? Color.white.opacity(0.08)
                : Color(nsColor: NSColor(srgbRed: 0.91, green: 0.90, blue: 0.88, alpha: 1))
            border = isDark
                ? Color.white.opacity(0.22)
                : Color.black.opacity(0.20)
        } else if prominent {
            foreground = isDark ? CNTheme.forestInkForeground : Color.white
            background = CNTheme.accent
            border = CNTheme.accent.opacity(isDark ? 0.9 : 0.85)
        } else {
            foreground = Color.primary
            background = isDark ? Color.white.opacity(0.11) : CNTheme.surfaceElevated
            border = isDark ? Color.white.opacity(0.22) : Color.black.opacity(0.18)
        }

        return Button(action: action) {
            Text(CNL10n.string(title))
                .font(.system(size: 12.5, weight: prominent ? .semibold : .medium))
                .foregroundStyle(foreground)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(border, lineWidth: 0.9)
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private var helperStatusPillStyle: StatusPill.Style {
        switch store.thermalHelperStatusKey {
        case "已启用": return .success
        case "需要批准": return .warning
        default: return .neutral
        }
    }

    private var helperDetail: String {
        if store.thermalFanless {
            return "这台 Mac 不能手动控速。已安装的助手仍可交还并卸载。"
        }
        if confirmedFanCount == nil {
            return "正在读取风扇硬件信息，确认存在风扇后才能安装温控助手。"
        }
        return "只有你点击安装时才会请求管理员权限。"
    }

    private var curveCard: some View {
        SurfaceCard(title: "温控曲线", symbol: "thermometer.medium", tint: CNTheme.warning) {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: Binding(
                    get: { store.thermalAutopilotEnabled },
                    set: { store.setThermalAutopilotEnabled($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(CNL10n.string("AI 算力热护航"))
                        Text(CNL10n.string("检测到本机推理或持续升温时切到强冷曲线，退载冷却后交还系统温控。"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                HStack(spacing: 8) {
                    StatusPill(
                        text: store.thermalEscortActive ? "热护航正在强冷" : "热护航跟随系统",
                        symbol: store.thermalEscortActive ? "fan.fill" : "fan",
                        style: store.thermalEscortActive ? .warning : .success
                    )
                    ThermalLeaseReadout(store: store, ticks: leaseTicks)
                }
                Picker(CNL10n.string("温控曲线"), selection: Binding(
                    get: { store.thermalCurveChoice },
                    set: { store.thermalCurveChoice = $0 }
                )) {
                    ForEach(ThermalCurveChoice.allCases) { choice in
                        Text(CNL10n.string(choice.titleKey)).tag(choice)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel(CNL10n.string("温控曲线"))
                if store.thermalCurveChoice == .custom {
                    curveEditor
                }
                Picker(CNL10n.string("租约"), selection: Binding(
                    get: { store.thermalControlLease },
                    set: { store.thermalControlLease = $0 }
                )) {
                    Text(CNL10n.string("租约 15 分钟")).tag(ThermalControlLease.fifteenMinutes)
                    Text(CNL10n.string("租约 30 分钟")).tag(ThermalControlLease.thirtyMinutes)
                    Text(CNL10n.string("租约 1 小时")).tag(ThermalControlLease.oneHour)
                }
                .pickerStyle(.segmented)
                .accessibilityLabel(CNL10n.string("租约"))
                speedControls
                HStack(spacing: 8) {
                    Button(CNL10n.string("按当前温度应用")) {
                        store.applySelectedCurveNow()
                    }
                    .buttonStyle(.borderedProminent)
                    Button(CNL10n.string("立即交还 macOS")) {
                        _ = store.handBackThermalControl()
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var curveEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            ThermalCurveCanvas(points: curveDraft) { index, temperature, percent, ended in
                guard curveDraft.indices.contains(index) else { return }
                curveDraft[index].temperatureCelsius = clampedTemperature(temperature, index: index)
                curveDraft[index].percent = min(100, max(0, percent))
                if ended {
                    commitCurve()
                }
            }
            ForEach(curveDraft.indices, id: \.self) { index in
                HStack(spacing: 8) {
                    Text(CNL10n.format("温度 %d", Int(curveDraft[index].temperatureCelsius.rounded())))
                        .font(.system(size: 12, design: .rounded))
                        .monospacedDigit()
                        .frame(width: 72, alignment: .leading)
                    Stepper(
                        CNL10n.string("温度"),
                        value: temperatureBinding(index),
                        in: temperatureRange(index),
                        step: 1
                    )
                    .labelsHidden()
                    Text(CNL10n.format("百分比 %d", Int(curveDraft[index].percent.rounded())))
                        .font(.system(size: 12, design: .rounded))
                        .monospacedDigit()
                        .frame(width: 84, alignment: .leading)
                    Stepper(
                        CNL10n.string("百分比"),
                        value: percentBinding(index),
                        in: 0...100,
                        step: 1
                    )
                    .labelsHidden()
                }
            }
            HStack(spacing: 8) {
                Button(CNL10n.string("增加曲线点")) { addCurvePoint() }
                    .buttonStyle(.bordered)
                    .disabled(curveDraft.count >= 6)
                Button(CNL10n.string("删除曲线点")) { removeCurvePoint() }
                    .buttonStyle(.bordered)
                    .disabled(curveDraft.count <= 2)
            }
            Text(CNL10n.string("自定义曲线至少保留两个温度点。百分比 0 表示该风扇的最低转速，不会停转。"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { curveDraft = store.thermalCustomPoints }
    }

    private var speedControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            if limits.count >= 2 {
                Toggle(isOn: Binding(
                    get: { store.thermalFansLinked },
                    set: { linked in
                        if !linked && fanPercents.count < limits.count {
                            fanPercents = Array(repeating: linkedPercent, count: limits.count)
                        }
                        store.setThermalFansLinked(linked)
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(CNL10n.string("风扇联动"))
                        Text(CNL10n.string("两台风扇共用一个百分比，各自落在自己的最低与最高转速之间。"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
            }
            if limits.isEmpty {
                Text(CNL10n.string("没有读到这台风扇的安全转速范围，不会写入。"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if store.thermalFansLinked || limits.count < 2 {
                speedSlider(
                    title: limits.count > 1 ? "联动转速" : "转速",
                    percent: $linkedPercent,
                    summary: limits.count > 1
                        ? linkedSummary(percent: linkedPercent, fanCount: limits.count)
                        : mappedCaption(limits[0], percent: linkedPercent)
                ) { editing in
                    if !editing { store.applyManualThermalPercent(linkedPercent) }
                }
                if limits.count > 1 {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(limits.enumerated()), id: \.element.index) { offset, limit in
                            Text(fanMappedCaption(offset: offset, limit: limit, percent: linkedPercent))
                                .font(.system(size: 12, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                ForEach(Array(limits.enumerated()), id: \.element.index) { offset, limit in
                    let binding = fanPercentBinding(offset)
                    speedSlider(
                        title: fanTitle(offset),
                        percent: binding,
                        summary: mappedCaption(limit, percent: binding.wrappedValue)
                    ) { editing in
                        if !editing { store.applyManualFanPercents(paddedFanPercents()) }
                    }
                }
            }
            Text(CNL10n.string("手动转速会关闭热护航。"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }

    private func speedSlider(
        title: String,
        percent: Binding<Double>,
        summary: String,
        onEditingChanged: @escaping (Bool) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(CNL10n.string(title))
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Text(summary)
                    .font(.system(size: 12, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: percent, in: 0...100, step: 1, onEditingChanged: onEditingChanged)
                .accessibilityLabel(CNL10n.string(title))
                .accessibilityValue(summary)
        }
    }

    private func linkedSummary(percent: Double, fanCount: Int) -> String {
        let pct = Int(min(100, max(0, percent)).rounded())
        if fanCount == 2 {
            return CNL10n.format("%d%% · 双风扇同步钳位", pct)
        }
        return CNL10n.format("%d%% · %d 台风扇同步钳位", pct, fanCount)
    }

    private func fanTitle(_ offset: Int) -> String {
        switch offset {
        case 0: return "风扇 1"
        case 1: return "风扇 2"
        case 2: return "风扇 3"
        case 3: return "风扇 4"
        default: return "转速"
        }
    }

    private func fanMappedCaption(offset: Int, limit: ThermalFanHardwareLimit, percent: Double) -> String {
        let rpm = limit.rpm(forPercent: percent).map { Int($0.rounded()) } ?? Int(limit.minRPM.rounded())
        return CNL10n.format(
            "%@：最低 %d · 最高 %d · 当前 %d RPM",
            CNL10n.string(fanTitle(offset)),
            Int(limit.minRPM.rounded()),
            Int(limit.maxRPM.rounded()),
            rpm
        )
    }

    private func mappedCaption(_ limit: ThermalFanHardwareLimit, percent: Double) -> String {
        let rpm = limit.rpm(forPercent: percent).map { Int($0.rounded()) } ?? Int(limit.minRPM.rounded())
        return CNL10n.format(
            "最低 %d · 最高 %d · 当前 %d RPM",
            Int(limit.minRPM.rounded()),
            Int(limit.maxRPM.rounded()),
            rpm
        )
    }

    private func paddedFanPercents() -> [Double] {
        var values = fanPercents
        while values.count < limits.count { values.append(linkedPercent) }
        return Array(values.prefix(limits.count))
    }

    private func fanPercentBinding(_ offset: Int) -> Binding<Double> {
        Binding(
            get: {
                if fanPercents.indices.contains(offset) { return fanPercents[offset] }
                return linkedPercent
            },
            set: { newValue in
                while fanPercents.count <= offset { fanPercents.append(linkedPercent) }
                fanPercents[offset] = min(100, max(0, newValue))
            }
        )
    }

    private func temperatureBinding(_ index: Int) -> Binding<Double> {
        Binding(
            get: { curveDraft[index].temperatureCelsius },
            set: { newValue in
                curveDraft[index].temperatureCelsius = min(
                    temperatureRange(index).upperBound,
                    max(temperatureRange(index).lowerBound, newValue)
                )
                commitCurve()
            }
        )
    }

    private func percentBinding(_ index: Int) -> Binding<Double> {
        Binding(
            get: { curveDraft[index].percent },
            set: { newValue in
                curveDraft[index].percent = min(100, max(0, newValue))
                commitCurve()
            }
        )
    }

    private func temperatureRange(_ index: Int) -> ClosedRange<Double> {
        let lower = index > 0 ? curveDraft[index - 1].temperatureCelsius + 1 : 0
        let upper = index + 1 < curveDraft.count ? curveDraft[index + 1].temperatureCelsius - 1 : 125
        return lower...max(lower, upper)
    }

    private func clampedTemperature(_ value: Double, index: Int) -> Double {
        let range = temperatureRange(index)
        return min(range.upperBound, max(range.lowerBound, value))
    }

    private func commitCurve() {
        _ = store.replaceCustomCurve(points: curveDraft)
        curveDraft = store.thermalCustomPoints
    }

    private func addCurvePoint() {
        guard curveDraft.count >= 2, curveDraft.count < 6 else { return }
        var bestGap = 0.0
        var insertAt = 1
        for index in 1..<curveDraft.count {
            let gap = curveDraft[index].temperatureCelsius - curveDraft[index - 1].temperatureCelsius
            if gap > bestGap {
                bestGap = gap
                insertAt = index
            }
        }
        guard bestGap >= 2 else { return }
        let left = curveDraft[insertAt - 1]
        let right = curveDraft[insertAt]
        curveDraft.insert(
            ThermalCurvePoint(
                temperatureCelsius: ((left.temperatureCelsius + right.temperatureCelsius) / 2).rounded(),
                percent: ((left.percent + right.percent) / 2).rounded()
            ),
            at: insertAt
        )
        commitCurve()
    }

    private func removeCurvePoint() {
        guard curveDraft.count > 2 else { return }
        curveDraft.removeLast()
        commitCurve()
    }
}

private struct ThermalCurveCanvas: View {
    let points: [ThermalCurvePoint]
    var onDrag: (Int, Double, Double, Bool) -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geo in
            let plot = geo.frame(in: .local).insetBy(dx: 14, dy: 14)
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(CNTheme.surfaceSubtle.opacity(colorScheme == .dark ? 0.65 : 0.78))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(CNTheme.hairline, lineWidth: 0.7)
                    )
                Path { path in
                    guard let first = points.first else { return }
                    path.move(to: position(first, plot: plot))
                    for point in points.dropFirst() {
                        path.addLine(to: position(point, plot: plot))
                    }
                }
                .stroke(CNTheme.accent, style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
                ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                    Circle()
                        .fill(CNTheme.forestInk)
                        .frame(width: 24, height: 24)
                        .overlay(Circle().fill(CNTheme.accent).frame(width: 8, height: 8))
                        .contentShape(Circle())
                        .position(position(point, plot: plot))
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    onDrag(
                                        index,
                                        temperature(at: value.location.x, plot: plot),
                                        percent(at: value.location.y, plot: plot),
                                        false
                                    )
                                }
                                .onEnded { value in
                                    onDrag(
                                        index,
                                        temperature(at: value.location.x, plot: plot),
                                        percent(at: value.location.y, plot: plot),
                                        true
                                    )
                                }
                        )
                        .accessibilityLabel(CNL10n.format("曲线点 %d", index + 1))
                }
            }
        }
        .frame(height: 168)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(CNL10n.string("自定义温控曲线"))
    }

    private func position(_ point: ThermalCurvePoint, plot: CGRect) -> CGPoint {
        CGPoint(
            x: plot.minX + CGFloat(unitTemperature(point.temperatureCelsius)) * plot.width,
            y: plot.minY + CGFloat(1 - min(1, max(0, point.percent / 100))) * plot.height
        )
    }

    private func temperature(at x: CGFloat, plot: CGRect) -> Double {
        guard plot.width > 0 else { return 40 }
        let unit = min(1, max(0, (x - plot.minX) / plot.width))
        return 20 + Double(unit) * 90
    }

    private func percent(at y: CGFloat, plot: CGRect) -> Double {
        guard plot.height > 0 else { return 0 }
        let unit = min(1, max(0, (y - plot.minY) / plot.height))
        return (1 - Double(unit)) * 100
    }

    private func unitTemperature(_ celsius: Double) -> Double {
        min(1, max(0, (celsius - 20) / 90))
    }
}

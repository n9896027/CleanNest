import SwiftUI
import CleanNestCore

struct PageHeader<Accessory: View>: View {
    let title: String
    let subtitle: String
    let eyebrow: String?
    @ViewBuilder let accessory: Accessory

    init(
        title: String,
        subtitle: String,
        eyebrow: String? = nil,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.title = title
        self.subtitle = subtitle
        self.eyebrow = eyebrow
        self.accessory = accessory()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 16) {
                titleBlock
                Spacer(minLength: 12)
                accessory
            }
            VStack(alignment: .leading, spacing: 11) {
                titleBlock
                accessory
            }
        }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let eyebrow {
                HStack(spacing: 6) {
                    Circle()
                        .fill(CNTheme.accent)
                        .frame(width: 5, height: 5)
                    Text(CNL10n.string(eyebrow))
                        .font(.system(size: 10.5, weight: .medium))
                        .tracking(0.4)
                        .foregroundStyle(.secondary)
                }
            }
            Text(CNL10n.string(title))
                .font(.system(size: 23, weight: .semibold))
                .tracking(-0.45)
            if !subtitle.isEmpty {
                Text(CNL10n.string(subtitle))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 680, alignment: .leading)
            }
        }
    }
}

extension PageHeader where Accessory == EmptyView {
    init(title: String, subtitle: String, eyebrow: String? = nil) {
        self.init(title: title, subtitle: subtitle, eyebrow: eyebrow) { EmptyView() }
    }
}

/// Optional context stays one click away; action gates and errors belong
/// outside this container so collapsing help cannot hide a live problem.
struct CNDetailSection<Content: View>: View {
    let title: String
    let summary: String?
    let symbol: String
    private let content: () -> Content
    private let externalExpansion: Binding<Bool>?
    @State private var expanded: Bool

    private var isExpanded: Binding<Bool> {
        externalExpansion ?? $expanded
    }

    init(title: String, summary: String? = nil, symbol: String = "info.circle",
         initiallyExpanded: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.summary = summary
        self.symbol = symbol
        self.content = content
        self.externalExpansion = nil
        _expanded = State(initialValue: initiallyExpanded)
    }

    init(title: String, summary: String? = nil, symbol: String = "info.circle",
         isExpanded: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.summary = summary
        self.symbol = symbol
        self.content = content
        self.externalExpansion = isExpanded
        _expanded = State(initialValue: isExpanded.wrappedValue)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { isExpanded.wrappedValue.toggle() } label: {
                HStack(spacing: 9) {
                    Image(systemName: symbol)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(CNL10n.string(title))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.primary)
                        if let summary {
                            Text(CNL10n.string(summary))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 8)
                    Image(systemName: isExpanded.wrappedValue ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .frame(minHeight: 30)
                .padding(.vertical, 8)
                .padding(.horizontal, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(CNL10n.string(title))
            .accessibilityValue(CNL10n.string(isExpanded.wrappedValue ? "已展开" : "已折叠"))
            .accessibilityHint(CNL10n.string(isExpanded.wrappedValue ? "收起详情" : "展开详情"))

            if isExpanded.wrappedValue {
                Rectangle()
                    .fill(CNTheme.divider)
                    .frame(height: 0.7)
                    .padding(.horizontal, 12)
                content().padding(12)
            }
        }
        .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(CNTheme.hairline, lineWidth: 0.7)
        )
    }
}

struct SurfaceCard<Content: View>: View {
    let title: String?
    let symbol: String?
    let brandMark: Bool
    let prominence: CNSurfaceProminence
    let tint: Color
    @ViewBuilder let content: Content

    init(
        title: String? = nil,
        symbol: String? = nil,
        brandMark: Bool = false,
        prominence: CNSurfaceProminence = .standard,
        tint: Color = CNTheme.accent,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.symbol = symbol
        self.brandMark = brandMark
        self.prominence = prominence
        self.tint = tint
        self.content = content()
    }

    private var symbolTint: Color {
        CNTheme.isAlert(tint) ? tint : .secondary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            if let title {
                HStack(spacing: 8) {
                    if brandMark {
                        CNNestMark(size: 22, castsShadow: false)
                    } else if let symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(symbolTint)
                            .frame(width: 18)
                    }
                    Text(CNL10n.string(title))
                        .font(.system(size: 13.5, weight: .semibold))
                        .tracking(-0.15)
                }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cnCard(prominence: prominence, tint: tint)
    }
}

struct ContentSectionHeader<Accessory: View>: View {
    let title: String
    let detail: String?
    let symbol: String
    let tint: Color
    @ViewBuilder let accessory: Accessory

    init(
        _ title: String,
        detail: String? = nil,
        symbol: String,
        tint: Color = CNTheme.accent,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.tint = tint
        self.accessory = accessory()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(CNL10n.string(title))
                .font(.system(size: 13.5, weight: .semibold))
                .tracking(-0.1)
            if let detail {
                Text("·")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Text(CNL10n.string(detail))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 10)
            accessory
        }
    }
}

extension ContentSectionHeader where Accessory == EmptyView {
    init(_ title: String, detail: String? = nil, symbol: String, tint: Color = CNTheme.accent) {
        self.init(title, detail: detail, symbol: symbol, tint: tint) { EmptyView() }
    }
}

struct MetricCard: View {
    let label: String
    let value: String
    let detail: String
    let symbol: String
    var tint: Color = CNTheme.accent

    private var isAlert: Bool {
        tint == CNTheme.warning || tint == CNTheme.danger
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isAlert ? tint : .secondary)
                Text(CNL10n.string(label))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            Text(CNL10n.string(value))
                .font(.system(size: 21, weight: .semibold))
                .tracking(-0.4)
                .foregroundStyle(isAlert ? tint : .primary)
                .monospacedMetric()
                .lineLimit(1)
            Text(CNL10n.string(detail))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(CNTheme.surface, in: RoundedRectangle(cornerRadius: CNTheme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: CNTheme.cardRadius, style: .continuous)
                .strokeBorder(isAlert ? tint.opacity(0.28) : CNTheme.hairline, lineWidth: 0.75)
        )
    }
}

/// Precision single-piece telemetry strip that replaces 4 tall separate metric cards
/// with a calibrated, hairline-divided horizontal instrument bar.
struct CNTelemetryCellData: Identifiable {
    let id: String
    let label: String
    let value: String
    let detail: String
    var symbol: String? = nil
    var statusDot: Color? = nil
    var valueTint: Color? = nil
    var isSelected: Bool = false
    var action: (() -> Void)? = nil
}

struct CNTelemetryRibbon: View {
    let cells: [CNTelemetryCellData]
    @State private var hoveredID: String?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                ForEach(Array(cells.enumerated()), id: \.element.id) { index, cell in
                    cellView(cell)
                    if index < cells.count - 1 {
                        Rectangle()
                            .fill(CNTheme.divider)
                            .frame(width: 0.75)
                            .padding(.vertical, 10)
                    }
                }
            }
            VStack(spacing: 0) {
                ForEach(Array(cells.enumerated()), id: \.element.id) { index, cell in
                    cellView(cell)
                    if index < cells.count - 1 {
                        Rectangle()
                            .fill(CNTheme.divider)
                            .frame(height: 0.75)
                            .padding(.horizontal, 12)
                    }
                }
            }
        }
        .background(CNTheme.surface, in: RoundedRectangle(cornerRadius: CNTheme.cardRadius, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: CNTheme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: CNTheme.cardRadius, style: .continuous)
                .strokeBorder(CNTheme.hairline, lineWidth: 0.75)
        )
    }

    @ViewBuilder
    private func cellView(_ cell: CNTelemetryCellData) -> some View {
        if let action = cell.action {
            Button(action: action) {
                cellBody(cell, interactive: true)
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                hoveredID = hovering ? cell.id : (hoveredID == cell.id ? nil : hoveredID)
            }
            .accessibilityLabel(
                CNL10n.format("%@：%@。%@", CNL10n.string(cell.label), cell.value, CNL10n.string(cell.detail))
            )
            .accessibilityAddTraits(cell.isSelected ? .isSelected : [])
        } else {
            cellBody(cell, interactive: false)
                .accessibilityElement(children: .combine)
        }
    }

    private func cellBody(_ cell: CNTelemetryCellData, interactive: Bool) -> some View {
        let isHovered = interactive && hoveredID == cell.id
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                if let dot = cell.statusDot {
                    Circle()
                        .fill(dot)
                        .frame(width: 5.5, height: 5.5)
                } else if let symbol = cell.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Text(CNL10n.string(cell.label))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if interactive {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .opacity(isHovered || cell.isSelected ? 1 : 0.45)
                }
            }
            Text(cell.value)
                .font(.system(size: 21, weight: .semibold))
                .tracking(-0.45)
                .foregroundStyle(cell.valueTint ?? .primary)
                .monospacedMetric()
                .lineLimit(1)
            Text(CNL10n.string(cell.detail))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            cell.isSelected
                ? CNTheme.accent.opacity(0.07)
                : (isHovered ? CNTheme.rowHover : Color.clear)
        )
        .overlay(alignment: .bottom) {
            if cell.isSelected {
                Rectangle()
                    .fill(CNTheme.accent)
                    .frame(height: 2)
            }
        }
        .contentShape(Rectangle())
    }
}

/// Crisp hardware keycap badge (e.g. `⌘1`, `⌘K`, `⌘,`).
struct CNKeycapBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .strokeBorder(CNTheme.hairline, lineWidth: 0.6)
            )
    }
}

/// Recessed segmented filter bar matching modern native macOS utility controls.
struct CNSegmentedFilterItem<ID: Hashable>: Identifiable {
    let id: ID
    let title: String
    var badgeCount: Int? = nil
    var isAlert: Bool = false
}

struct CNSegmentedFilterBar<ID: Hashable>: View {
    let items: [CNSegmentedFilterItem<ID>]
    @Binding var selection: ID

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 3) {
                ForEach(items) { item in
                    let isSelected = selection == item.id
                    Button {
                        selection = item.id
                    } label: {
                        HStack(spacing: 5) {
                            Text(item.title)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? .primary : .secondary)
                                .lineLimit(1)
                            if let count = item.badgeCount {
                                Text(verbatim: "\(count)")
                                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                                    .foregroundStyle(
                                        item.isAlert && count > 0
                                            ? CNTheme.warning
                                            : (isSelected ? CNTheme.accent : .secondary)
                                    )
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(
                                        (item.isAlert && count > 0)
                                            ? CNTheme.warning.opacity(0.14)
                                            : Color.primary.opacity(isSelected ? 0.06 : 0.03),
                                        in: Capsule()
                                    )
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                    .fill(CNTheme.surfaceElevated)
                                    .shadow(color: Color.black.opacity(0.08), radius: 2, y: 1)
                            }
                        }
                        .overlay {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                    .strokeBorder(CNTheme.hairline, lineWidth: 0.65)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(isSelected ? CNL10n.string("已选中") : "")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(3)
            .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    .strokeBorder(CNTheme.hairline, lineWidth: 0.65)
            )
        }
    }
}

struct CapacityBar: View {
    let used: Int64
    let total: Int64
    var tint: Color = CNTheme.accent

    private var fraction: Double {
        guard total > 0 else { return 0 }
        return min(1, max(0, Double(used) / Double(total)))
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(CNTheme.surfaceSubtle)
                Capsule()
                    .fill(tint)
                    .frame(width: max(5, proxy.size.width * fraction))
            }
        }
        .frame(height: 6)
        .accessibilityLabel(CNL10n.format("磁盘已使用 %d 百分比", Int(fraction * 100)))
    }
}

/// Calibrated micro-dot telemetry badge:
/// Normal & healthy states stay calm on neutral graphite with a 5.5pt indicator dot;
/// warning & danger states tint softly so real risks immediately stand out.
struct StatusPill: View {
    enum Style { case neutral, success, warning, danger }

    let text: String
    let symbol: String?
    var style: Style = .neutral

    private var dotColor: Color {
        switch style {
        case .neutral: return CNTheme.accent
        case .success: return CNTheme.success
        case .warning: return CNTheme.warning
        case .danger: return CNTheme.danger
        }
    }

    private var isAlert: Bool {
        style == .warning || style == .danger
    }

    var body: some View {
        HStack(spacing: 5) {
            if isAlert, let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(dotColor)
            } else {
                Circle()
                    .fill(dotColor)
                    .frame(width: 5.5, height: 5.5)
            }
            Text(CNL10n.string(text))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isAlert ? dotColor : .secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(
            isAlert ? dotColor.opacity(0.11) : CNTheme.surfaceSubtle,
            in: Capsule()
        )
        .overlay(
            Capsule()
                .strokeBorder(isAlert ? dotColor.opacity(0.26) : CNTheme.hairline, lineWidth: 0.65)
        )
    }
}

struct AIFeedbackControl: View {
    let feedback: Bool?
    let onSelect: (Bool) -> Void

    var body: some View {
        HStack(spacing: 7) {
            Text(feedback == nil ? "这次建议有帮助吗？" : "已记住本次评价")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button {
                onSelect(true)
            } label: {
                Label("有帮助", systemImage: "hand.thumbsup")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(feedback == true ? CNTheme.success : nil)
            .disabled(feedback != nil)

            Button {
                onSelect(false)
            } label: {
                Label("不准确", systemImage: "hand.thumbsdown")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(feedback == false ? CNTheme.warning : nil)
            .disabled(feedback != nil)
        }
        .accessibilityElement(children: .contain)
    }
}

struct InlineBanner: View {
    enum Kind { case info, success, warning, error }

    let title: String
    let detail: String
    let kind: Kind
    var actionTitle: String?
    var action: (() -> Void)?

    private var tint: Color {
        switch kind {
        case .info: return CNTheme.accent
        case .success: return CNTheme.success
        case .warning: return CNTheme.warning
        case .error: return CNTheme.danger
        }
    }

    private var isAlert: Bool {
        kind == .warning || kind == .error
    }

    private var symbol: String {
        switch kind {
        case .info: return "info.circle"
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .font(.system(size: 14, weight: .semibold))
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(CNL10n.string(title))
                    .font(.system(size: 12.5, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(CNL10n.string(detail))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let actionTitle, let action {
                Button(action: action) { Text(CNL10n.string(actionTitle)) }
                    .controlSize(.small)
                    .fixedSize()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            isAlert ? tint.opacity(0.075) : CNTheme.surfaceSubtle,
            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(isAlert ? tint.opacity(0.24) : CNTheme.hairline, lineWidth: 0.7)
        )
    }
}

struct EmptyPanel: View {
    let symbol: String
    let title: String
    let detail: String
    let actionTitle: String?
    let action: (() -> Void)?

    init(symbol: String, title: String, detail: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.symbol = symbol
        self.title = title
        self.detail = detail
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(CNTheme.surfaceSubtle)
                    .frame(width: 48, height: 48)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(CNTheme.hairline, lineWidth: 0.75)
                    )
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(CNTheme.accent)
            }
            Text(CNL10n.string(title))
                .font(.system(size: 15.5, weight: .semibold))
                .tracking(-0.2)
            Text(CNL10n.string(detail))
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            if let actionTitle, let action {
                Button(action: action) { Text(CNL10n.string(actionTitle)) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 224)
        .cnCard()
    }
}

struct OperationBanner: View {
    @EnvironmentObject private var store: AppStore

    private var tint: Color {
        switch store.phase {
        case .success: return CNTheme.success
        case .failed: return CNTheme.danger
        case .checking, .scanning, .executing: return CNTheme.accent
        case .idle: return .clear
        }
    }

    var body: some View {
        if let message = store.phase.message {
            HStack(spacing: 10) {
                if store.phase.isBusy {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: store.phase == .success(message) ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(tint)
                }
                Text(message).font(.system(size: 12.5, weight: .medium))
                Spacer()
                if !store.lastTechnicalDetail.isEmpty && !store.phase.isBusy {
                    Button("详情") { store.showTechnicalDetail() }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(CNTheme.accent)
                }
                if !store.phase.isBusy {
                    Button { store.dismissPhase() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("关闭提示")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(CNTheme.surfaceElevated)
            .overlay(alignment: .top) {
                Rectangle().fill(CNTheme.hairline).frame(height: 0.75)
            }
        }
    }
}

struct ReviewBar: View {
    let count: Int
    let bytes: Int64
    let actionTitle: String
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(CNL10n.format("已选 %d 项", count))
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                Text(CNL10n.format("预计可释放 %@ · 移到废纸篓", CleanNestFormatting.bytes(bytes)))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer()
            Button(action: action) { Text(CNL10n.string(actionTitle)) }
                .buttonStyle(.borderedProminent)
                .disabled(disabled)
        }
        .padding(.horizontal, CNTheme.pagePadding)
        .padding(.vertical, 11)
        .background(CNTheme.surfaceElevated)
        .overlay(alignment: .top) {
            Rectangle().fill(CNTheme.hairline).frame(height: 0.75)
        }
    }
}

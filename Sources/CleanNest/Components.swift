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
            VStack(alignment: .leading, spacing: 10) {
                titleBlock
                accessory
            }
        }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(CNL10n.string(title))
                .font(.system(size: 24, weight: .semibold))
                .tracking(-0.45)
            if !subtitle.isEmpty {
                Text(CNL10n.string(subtitle))
                    .font(.system(size: 13))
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

/// Unified Primary Optical Aurora Action Capsule (replaces legacy dark/light ceramic CTA).
struct CNCeramicActionButton: View {
    let title: String
    var symbol: String? = nil
    var disabled: Bool = false
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6.5) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(disabled ? .secondary : CNSurfaceTokens.accent(for: colorScheme))
                }
                Text(CNL10n.string(title))
                    .lineLimit(1)
            }
        }
        .cnPrimaryAuroraButton(size: .regular)
        .fixedSize(horizontal: true, vertical: false)
        .disabled(disabled)
    }
}

/// Compact Monospaced Engineering Protocol / Hardware Tag (e.g. `0.0.0.0`, `TCC`, `NVMe`, `< 8KB`).
struct CNTelemetryTag: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2.5)
            .cnOpticalInnerBlock(cornerRadius: 6)
    }
}

/// Continuous Optical / Porcelain Glaze Spectrum Allocation Gauge (replaces legacy 44-tick blocky bar).
struct CNVernierAllocationBar: View {
    let totalBytes: Int64
    let freeBytes: Int64
    let candidateBytes: Int64

    var body: some View {
        CNSpectrumAllocationBar(
            totalBytes: totalBytes,
            freeBytes: freeBytes,
            candidateBytes: candidateBytes,
            showBoundaryOrb: true
        )
    }
}

/// Scheme C Open Borderless Paper Section & Row (eliminates nested card cages).
struct CNOpenPaperSection<Content: View, Trailing: View>: View {
    let title: String
    let trailing: Trailing
    @ViewBuilder let content: Content

    init(
        _ title: String,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.trailing = trailing()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(CNL10n.string(title))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                trailing
            }
            .padding(.bottom, 10)

            Rectangle()
                .fill(CNTheme.divider)
                .frame(height: 0.75)

            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension CNOpenPaperSection where Trailing == EmptyView {
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.init(title, trailing: { EmptyView() }, content: content)
    }
}

struct CNOpenPaperRow: View {
    enum Indicator {
        case calm
        case active
        case warning
        case danger

        var color: Color {
            switch self {
            case .calm: return Color.secondary.opacity(0.45)
            case .active: return CNTheme.accent
            case .warning: return CNTheme.warning
            case .danger: return CNTheme.danger
            }
        }
    }

    let indicator: Indicator
    let title: String
    var badge: String? = nil
    var note: String? = nil
    let trailingText: String
    var showsDivider: Bool = true
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 0) {
            Button(action: action) {
                HStack(alignment: .center, spacing: 9) {
                    Circle()
                        .fill(indicator.color)
                        .frame(width: 6, height: 6)
                        .shadow(
                            color: indicator == .warning
                                ? CNTheme.warning.opacity(0.45)
                                : (indicator == .active ? CNTheme.accent.opacity(0.45) : .clear),
                            radius: 3
                        )

                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(spacing: 7) {

                        Text(title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if let badge, !badge.isEmpty {
                            CNTelemetryTag(text: CNL10n.string(badge))
                        }
                    }

                    if let note, !note.isEmpty {
                        Text(note)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }

                Spacer(minLength: 10)

                HStack(spacing: 4) {
                    Text(trailingText)
                        .font(.system(
                            size: 12.5,
                            weight: (indicator == .warning || indicator == .danger) ? .medium : .regular
                        ))
                        .foregroundStyle(
                            indicator == .warning
                                ? CNTheme.warning
                                : (indicator == .danger ? CNTheme.danger : Color.secondary)
                        )
                        .monospacedDigit()
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(
                            indicator == .warning
                                ? CNTheme.warning.opacity(0.8)
                                : Color(nsColor: .tertiaryLabelColor)
                        )
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.vertical, 11.5)
                .padding(.horizontal, 4)
                .background(
                    isHovered ? CNTheme.rowHover : Color.clear,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }

            if showsDivider {
                Rectangle()
                    .fill(CNTheme.divider)
                    .frame(height: 0.65)
            }
        }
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
                .padding(.vertical, 9)
                .padding(.horizontal, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(CNL10n.string(title))
            .accessibilityValue(CNL10n.string(isExpanded.wrappedValue ? "已展开" : "已折叠"))
            .accessibilityHint(CNL10n.string(isExpanded.wrappedValue ? "收起详情" : "展开详情"))

            if isExpanded.wrappedValue {
                CNOpticalDivider()
                    .padding(.horizontal, 13)
                content().padding(13)
            }
        }
        .cnOpticalInnerBlock(cornerRadius: CNSurfaceTokens.innerBlockRadius)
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
        VStack(alignment: .leading, spacing: 14) {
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
            Text(CNL10n.string(title))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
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
        CNTheme.isAlert(tint)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(isAlert ? tint : CNTheme.accent.opacity(0.65))
                    .frame(width: 6, height: 6)
                Text(CNL10n.string(label))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            Text(CNL10n.string(value))
                .font(.system(size: 23, weight: .semibold))
                .tracking(-0.5)
                .foregroundStyle(isAlert ? tint : .primary)
                .monospacedMetric()
                .lineLimit(1)
            Text(CNL10n.string(detail))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .cnGlassSurface(.l1Stage, cornerRadius: CNSurfaceTokens.cardRadius)
        .overlay {
            if isAlert {
                RoundedRectangle(cornerRadius: CNSurfaceTokens.cardRadius, style: .continuous)
                    .strokeBorder(tint.opacity(0.34), lineWidth: 1.0)
                    .allowsHitTesting(false)
            }
        }
    }
}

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

/// Warm-Stone Sculptural Summary Strip (soft linen sheet, delicate vertical hairlines, zero harsh box cage).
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
                            .padding(.vertical, 12)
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
                            .padding(.horizontal, 14)
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: CNSurfaceTokens.cardRadius, style: .continuous))
        .cnGlassSurface(.l1Stage, cornerRadius: CNSurfaceTokens.cardRadius)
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
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                if let dot = cell.statusDot {
                    Circle()
                        .fill(dot)
                        .frame(width: 6, height: 6)
                } else if let symbol = cell.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Text(CNL10n.string(cell.label))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if interactive {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .opacity(isHovered || cell.isSelected ? 0.9 : 0.4)
                }
            }
            Text(cell.value)
                .font(.system(size: 24, weight: .semibold))
                .tracking(-0.55)
                .foregroundStyle(cell.valueTint ?? .primary)
                .monospacedMetric()
                .lineLimit(1)
            Text(CNL10n.string(cell.detail))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            cell.isSelected
                ? CNTheme.accent.opacity(0.065)
                : (isHovered ? CNTheme.rowHover : Color.clear)
        )
        .overlay(alignment: .bottom) {
            if cell.isSelected {
                Capsule()
                    .fill(CNTheme.accent)
                    .frame(height: 2.5)
                    .padding(.horizontal, 16)
            }
        }
        .contentShape(Rectangle())
    }
}

struct CNKeycapBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 5.5, style: .continuous))
    }
}

/// Glisse Liquid Glass Segmented Filter Capsule (luminous floating glass thumb inside a soft track).
struct CNSegmentedFilterItem<ID: Hashable>: Identifiable {
    let id: ID
    let title: String
    var badgeCount: Int? = nil
    var isAlert: Bool = false
}

struct CNSegmentedFilterBar<ID: Hashable>: View {
    let items: [CNSegmentedFilterItem<ID>]
    @Binding var selection: ID
    var scrollsHorizontally: Bool = true

    init(
        items: [CNSegmentedFilterItem<ID>],
        selection: Binding<ID>,
        scrollsHorizontally: Bool = true
    ) {
        self.items = items
        self._selection = selection
        self.scrollsHorizontally = scrollsHorizontally
    }

    init(
        items: [ID],
        selection: Binding<ID>,
        scrollsHorizontally: Bool = true,
        label: (ID) -> String
    ) {
        self.items = items.map { CNSegmentedFilterItem(id: $0, title: label($0)) }
        self._selection = selection
        self.scrollsHorizontally = scrollsHorizontally
    }

    var body: some View {
        CNAuroraSegmentedControl(
            items: items.map {
                CNAuroraSegmentItem(
                    id: $0.id,
                    title: $0.title,
                    badgeCount: $0.badgeCount,
                    isAlert: $0.isAlert,
                    isVerbatim: true
                )
            },
            selection: $selection,
            scrollsHorizontally: scrollsHorizontally
        )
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
                Capsule().fill(Color.primary.opacity(0.065))
                Capsule()
                    .fill(tint)
                    .frame(width: max(6, proxy.size.width * fraction))
            }
        }
        .frame(height: 7)
        .accessibilityLabel(CNL10n.format("磁盘已使用 %d 百分比", Int(fraction * 100)))
    }
}

struct StatusPill: View {
    enum Style { case neutral, success, warning, danger }

    let text: String
    let symbol: String?
    var style: Style = .neutral
    var showDot: Bool = true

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
        HStack(spacing: 5.5) {
            if isAlert, let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(dotColor)
            } else if showDot {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
            }
            Text(CNL10n.string(text))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(isAlert ? dotColor : (style == .success && !showDot ? dotColor : .secondary))
        }
        .padding(.horizontal, 9.5)
        .padding(.vertical, 4)
        .background(
            isAlert
                ? dotColor.opacity(0.11)
                : (style == .success && !showDot ? dotColor.opacity(0.10) : Color.primary.opacity(0.055)),
            in: Capsule()
        )
        .overlay {
            if isAlert || (style == .success && !showDot) {
                Capsule()
                    .strokeBorder(dotColor.opacity(0.24), lineWidth: 0.65)
            }
        }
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
            .cnGlassButton()
            .controlSize(.small)
            .tint(feedback == true ? CNTheme.success : nil)
            .disabled(feedback != nil)

            Button {
                onSelect(false)
            } label: {
                Label("不准确", systemImage: "hand.thumbsdown")
            }
            .cnGlassButton()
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
                    .font(.system(size: 13, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(CNL10n.string(detail))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let actionTitle, let action {
                Button(action: action) { Text(CNL10n.string(actionTitle)) }
                    .cnGlassButton()
                    .controlSize(.small)
                    .fixedSize()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .cnOpticalInnerBlock(
            cornerRadius: CNSurfaceTokens.innerBlockRadius,
            tint: isAlert ? tint : nil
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
        VStack(spacing: 13) {
            ZStack {
                Circle()
                    .fill(CNTheme.accent.opacity(0.09))
                    .frame(width: 50, height: 50)
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(CNTheme.accent)
            }
            Text(CNL10n.string(title))
                .font(.system(size: 16, weight: .semibold))
                .tracking(-0.2)
            Text(CNL10n.string(detail))
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            if let actionTitle, let action {
                CNCeramicActionButton(title: actionTitle, action: action)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 220)
        .cnCard(prominence: .prominent)
    }
}

/// Floating Liquid Glass Operation Toast (replaces rigid edge-to-edge bottom footer strip).
struct OperationBanner: View {
    @EnvironmentObject private var store: AppStore

    private var tint: Color {
        switch store.phase {
        case .success: return CNTheme.success
        case .warning: return CNTheme.warning
        case .failed: return CNTheme.danger
        case .checking, .scanning, .executing: return CNTheme.accent
        case .idle: return .clear
        }
    }

    private var statusSymbol: String {
        switch store.phase {
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .failed, .idle, .checking, .scanning, .executing: return "exclamationmark.circle.fill"
        }
    }

    var body: some View {
        if let message = store.phase.message {
            HStack(spacing: 10) {
                if store.phase.isBusy {
                    StaticBusyIndicator().controlSize(.small)
                } else {
                    Image(systemName: statusSymbol)
                        .foregroundStyle(tint)
                }
                Text(message).font(.system(size: 12.5, weight: .medium))
                Spacer()
                if !store.lastTechnicalDetail.isEmpty && !store.phase.isBusy {
                    Button("详情") { store.showTechnicalDetail() }
                        .cnGhostPillButton(size: .mini)
                }
                if !store.phase.isBusy {
                    Button { store.dismissPhase() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .cnGhostPillButton(iconOnly: true, size: .mini)
                    .accessibilityLabel("关闭提示")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .cnLiquidGlassCapsule()
            .padding(.horizontal, 26)
            .padding(.bottom, 12)
        }
    }
}

/// Floating Liquid Glass Review Bar (floats above scrolling content per Glisse `Toolbar` rules).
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
            CNCeramicActionButton(title: actionTitle, disabled: disabled, action: action)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .cnLiquidGlass(cornerRadius: 16, interactive: true)
        .padding(.horizontal, 26)
        .padding(.bottom, 14)
    }
}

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

/// v0.14.5 Dual-Material Primary Action Capsule:
/// - Dark Mode: Matte Obsidian Capsule + Thin-Film Iridescent Rim
/// - Light Mode: Domed Glazed Porcelain & Akoya Nacre Capsule (replaces harsh black rectangle on white porcelain)
struct CNCeramicActionButton: View {
    let title: String
    var symbol: String? = nil
    var disabled: Bool = false
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovered = false

    var body: some View {
        let isDark = (colorScheme == .dark)
        Button(action: action) {
            HStack(spacing: 6.5) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isDark ? CNTheme.haloCyan : CNTheme.accent)
                }
                Text(CNL10n.string(title))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(isDark ? Color.white : Color(red: 0.094, green: 0.098, blue: 0.122))
                    .lineLimit(1)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8.5)
            .background {
                if isDark {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: isHovered
                                    ? [Color(red: 0.086, green: 0.106, blue: 0.157), Color(red: 0.047, green: 0.059, blue: 0.090)]
                                    : [Color(red: 0.067, green: 0.082, blue: 0.122), Color(red: 0.039, green: 0.047, blue: 0.071)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                } else {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white,
                                    Color(red: 0.992, green: 0.976, blue: 0.980),
                                    Color(red: 0.949, green: 0.937, blue: 0.965)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .shadow(.inner(color: .white, radius: 1.0, x: 0, y: 1.6))
                            .shadow(.inner(color: Color(red: 0.74, green: 0.71, blue: 0.80).opacity(0.28), radius: 2.0, x: 0, y: -1.6))
                        )
                }
            }
            .overlay {
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: isDark
                                ? [CNTheme.haloCoral.opacity(0.88), CNTheme.haloViolet.opacity(0.75), CNTheme.haloCyan.opacity(0.92)]
                                : [
                                    Color(red: 0.949, green: 0.655, blue: 0.608),
                                    Color(red: 0.741, green: 0.655, blue: 0.941),
                                    Color(red: 0.502, green: 0.792, blue: 0.886)
                                ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: isDark ? 1.25 : 1.35
                    )
            }
            .shadow(
                color: disabled || reduceTransparency
                    ? .clear
                    : (isDark
                        ? CNTheme.haloCyan.opacity(isHovered ? 0.26 : 0.16)
                        : Color(red: 0.34, green: 0.29, blue: 0.36).opacity(isHovered ? 0.14 : 0.09)),
                radius: 9,
                y: 3
            )
            .opacity(disabled ? 0.44 : 1.0)
        }
        .buttonStyle(.plain)
        .contentShape(Capsule())
        .fixedSize(horizontal: true, vertical: false)
        .disabled(disabled)
        .onHover { hovering in
            isHovered = disabled ? false : hovering
        }
        .onChange(of: disabled) { _, isDisabled in
            if isDisabled { isHovered = false }
        }
    }
}

/// Compact Monospaced Engineering Protocol / Hardware Tag (e.g. `0.0.0.0`, `TCC`, `NVMe`, `< 8KB`).
struct CNTelemetryTag: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .strokeBorder(CNTheme.hairline, lineWidth: 0.55)
            )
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
                Rectangle()
                    .fill(CNTheme.divider)
                    .frame(height: 0.65)
                    .padding(.horizontal, 13)
                content().padding(13)
            }
        }
        .background(CNTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(CNTheme.hairline, lineWidth: 0.6)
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
        .background(CNTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isAlert ? tint.opacity(0.24) : CNTheme.hairline, lineWidth: 0.65)
        )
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
        .background(CNTheme.surface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(CNTheme.hairline, lineWidth: 0.65)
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
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(items: [CNSegmentedFilterItem<ID>], selection: Binding<ID>) {
        self.items = items
        self._selection = selection
    }

    init(items: [ID], selection: Binding<ID>, label: (ID) -> String) {
        self.items = items.map { CNSegmentedFilterItem(id: $0, title: label($0)) }
        self._selection = selection
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 3) {
                ForEach(items) { item in
                    let isSelected = selection == item.id
                    Button {
                        if reduceMotion {
                            selection = item.id
                        } else {
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                                selection = item.id
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(item.title)
                                .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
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
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 1)
                                    .background(
                                        (item.isAlert && count > 0)
                                            ? CNTheme.warning.opacity(0.14)
                                            : Color.primary.opacity(isSelected ? 0.065 : 0.035),
                                        in: Capsule()
                                    )
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5.5)
                        .background {
                            if isSelected {
                                if colorScheme == .dark {
                                    Capsule()
                                        .fill(CNTheme.glassActiveFill)
                                        .shadow(color: Color.black.opacity(0.35), radius: 4, y: 1.5)
                                } else {
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: [.white, Color(red: 0.973, green: 0.961, blue: 0.941)],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                            .shadow(.inner(color: .white, radius: 0.8, x: 0, y: 1.2))
                                            .shadow(.inner(color: Color(red: 0.74, green: 0.71, blue: 0.67).opacity(0.28), radius: 1.8, x: 0, y: -1.2))
                                        )
                                        .shadow(color: Color(red: 0.28, green: 0.25, blue: 0.22).opacity(0.11), radius: 5, y: 2)
                                }
                            }
                        }
                        .overlay {
                            if isSelected {
                                Capsule()
                                    .strokeBorder(
                                        colorScheme == .dark ? Color.white.opacity(0.14) : Color.white,
                                        lineWidth: 0.75
                                    )
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(isSelected ? CNL10n.string("已选中") : "")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(3.5)
            .background {
                if colorScheme == .dark {
                    Capsule()
                        .fill(Color(red: 0.047, green: 0.055, blue: 0.078))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.07), lineWidth: 0.65))
                } else {
                    // Carved Concave Bisque Porcelain Groove
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.898, green: 0.882, blue: 0.855),
                                    Color(red: 0.933, green: 0.918, blue: 0.894)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .shadow(.inner(color: Color(red: 0.36, green: 0.32, blue: 0.28).opacity(0.16), radius: 3, x: 0, y: 1.8))
                        )
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.85), lineWidth: 0.65))
                }
            }
        }
        .onMoveCommand { direction in
            guard let currentIndex = items.firstIndex(where: { $0.id == selection }),
                  !items.isEmpty else { return }
            let nextIndex: Int?
            switch direction {
            case .left:
                nextIndex = max(0, currentIndex - 1)
            case .right:
                nextIndex = min(items.count - 1, currentIndex + 1)
            default:
                nextIndex = nil
            }
            if let nextIndex, nextIndex != currentIndex {
                let targetID = items[nextIndex].id
                if reduceMotion {
                    selection = targetID
                } else {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                        selection = targetID
                    }
                }
            }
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
                : (style == .success && !showDot ? dotColor.opacity(0.10) : CNTheme.surfaceSubtle),
            in: Capsule()
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    isAlert
                        ? dotColor.opacity(0.24)
                        : (style == .success && !showDot ? dotColor.opacity(0.24) : CNTheme.hairline),
                    lineWidth: 0.65
                )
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
        .background(
            isAlert ? tint.opacity(0.08) : CNTheme.surfaceSubtle,
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(isAlert ? tint.opacity(0.22) : CNTheme.hairline, lineWidth: 0.65)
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
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: statusSymbol)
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

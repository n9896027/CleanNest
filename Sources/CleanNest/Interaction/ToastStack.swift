import Foundation
import Observation
import SwiftUI

struct CNToastItem: Identifiable, Equatable {
    enum Tone: String, Equatable {
        case info
        case success
        case warning
        case danger
    }

    let id: UUID
    let title: String
    let detail: String
    let tone: Tone
    let createdAt: Date
    let duration: TimeInterval

    init(
        id: UUID = UUID(),
        title: String,
        detail: String,
        tone: Tone = .info,
        createdAt: Date = Date(),
        duration: TimeInterval = 5.0
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.tone = tone
        self.createdAt = createdAt
        self.duration = duration
    }
}

/// Manages up to 3 active stacked toasts with pause-on-hover countdown.
@MainActor
@Observable
final class CNToastCenter {
    private(set) var items: [CNToastItem] = []
    var isHoverExpanded: Bool = false {
        didSet {
            if isHoverExpanded {
                pauseDismissTimers()
            } else {
                resumeDismissTimers()
            }
        }
    }

    @ObservationIgnored
    private var dismissTasks: [UUID: Task<Void, Never>] = [:]

    func push(
        title: String,
        detail: String,
        tone: CNToastItem.Tone = .info,
        duration: TimeInterval = 5.0
    ) {
        let item = CNToastItem(title: title, detail: detail, tone: tone, duration: duration)
        items.insert(item, at: 0)
        if items.count > 3 {
            let overflow = items.dropFirst(3)
            for old in overflow {
                dismissTasks[old.id]?.cancel()
                dismissTasks.removeValue(forKey: old.id)
            }
            items = Array(items.prefix(3))
        }
        if !isHoverExpanded && duration > 0 {
            scheduleDismiss(for: item)
        }
    }

    func dismiss(id: UUID) {
        dismissTasks[id]?.cancel()
        dismissTasks.removeValue(forKey: id)
        items.removeAll { $0.id == id }
    }

    func clearAll() {
        dismissTasks.values.forEach { $0.cancel() }
        dismissTasks.removeAll()
        items.removeAll()
    }

    private func scheduleDismiss(for item: CNToastItem) {
        dismissTasks[item.id]?.cancel()
        let id = item.id
        let wait = item.duration
        dismissTasks[id] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self, !self.isHoverExpanded else { return }
            self.dismiss(id: id)
        }
    }

    private func pauseDismissTimers() {
        dismissTasks.values.forEach { $0.cancel() }
        dismissTasks.removeAll()
    }

    private func resumeDismissTimers() {
        for item in items where item.duration > 0 {
            scheduleDismiss(for: item)
        }
    }
}

/// Bottom-right Z-depth stacked toast cascade (max 3 L2 glass cards, zero collision with FloatingPillNav).
/// - Stacked depth: rear cards cascade at `scale 0.95 / 0.90`, `y -10 / -20`, `opacity 0.7 / 0.4`, `blur 0 / 1pt`.
/// - Hover expands into a crisp vertical list via `spring(duration: 0.4, bounce: 0)` and pauses countdown.
/// - New toasts slide up from `y + 16, scale 0.96`.
/// - Reduce Motion uses pure cross-fade without stack translation.
struct ToastStack: View {
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(LiveSurfaceGate.self) private var gate
    @Environment(SurfaceInteractionState.self) private var surfaceState

    @State private var localHovered = false

    private var isReduced: Bool {
        reduceMotion || gate.reduceMotionActive
    }

    private var isExpanded: Bool {
        if let synthetic = surfaceState.syntheticToastHovered {
            return synthetic
        }
        return localHovered
    }

    private var visibleItems: [CNToastItem] {
        Array(surfaceState.toastCenter.items.prefix(3))
    }

    var body: some View {
        let items = visibleItems
        if !items.isEmpty {
            let expanded = isExpanded
            let cardHeight: CGFloat = 66
            let expandedSpacing: CGFloat = 12
            let containerHeight: CGFloat = expanded
                ? CGFloat(items.count) * cardHeight + CGFloat(max(0, items.count - 1)) * expandedSpacing
                : cardHeight + CGFloat(max(0, items.count - 1)) * 12

            ZStack(alignment: .bottomTrailing) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let stackScale: CGFloat = expanded ? 1.0 : (index == 0 ? 1.0 : (index == 1 ? 0.95 : 0.90))
                    let stackYOffset: CGFloat = expanded
                        ? -CGFloat(index) * (cardHeight + expandedSpacing)
                        : (isReduced ? 0 : -CGFloat(index) * 10)
                    let stackOpacity: Double = expanded ? 1.0 : (index == 0 ? 1.0 : (index == 1 ? 0.72 : 0.44))
                    let stackBlur: CGFloat = (expanded || isReduced) ? 0 : (index >= 2 ? 0.8 : 0)
                    let showsInnerContent = expanded || index == 0

                    toastCard(item: item, isFront: index == 0 || expanded, showsInnerContent: showsInnerContent)
                        .frame(width: 320, height: cardHeight)
                        .scaleEffect(stackScale, anchor: .bottom)
                        .offset(y: stackYOffset)
                        .opacity(stackOpacity)
                        .blur(radius: stackBlur)
                        .zIndex(Double(items.count - index))
                        .transition(
                            isReduced
                                ? .opacity
                                : .asymmetric(
                                    insertion: .opacity.combined(with: .offset(y: 16)).combined(with: .scale(scale: 0.96)),
                                    removal: .opacity.combined(with: .offset(y: 10))
                                )
                        )
                }
            }
            .frame(width: 320, height: containerHeight, alignment: .bottomTrailing)
            .background {
                GeometryReader { geo in
                    let f = geo.frame(in: .named("cn.window"))
                    Color.clear
                        .onAppear { surfaceState.recordedAnchors["toast.stack"] = CGPoint(x: f.midX, y: f.maxY - 33) }
                        .onChange(of: f) { _, nf in surfaceState.recordedAnchors["toast.stack"] = CGPoint(x: nf.midX, y: nf.maxY - 33) }
                }
            }
            .animation(
                CNMotion.resolved(CNMotion.toastExpand, gate: gate, reduceMotion: reduceMotion),
                value: expanded
            )
            .animation(
                CNMotion.resolved(CNMotion.toastExpand, gate: gate, reduceMotion: reduceMotion),
                value: items.map(\.id)
            )
            .onHover { hovering in
                localHovered = hovering
                surfaceState.toastCenter.isHoverExpanded = hovering
            }
            .onChange(of: surfaceState.syntheticToastHovered) { _, synthetic in
                if let synthetic {
                    surfaceState.toastCenter.isHoverExpanded = synthetic
                }
            }
        }
    }

    private func toastCard(item: CNToastItem, isFront: Bool, showsInnerContent: Bool) -> some View {
        let dotColor = toneColor(for: item.tone)
        let shape = RoundedRectangle(cornerRadius: CNSurfaceTokens.cardRadius, style: .continuous)
        return HStack(spacing: 12) {
            // Semantic status dot (10pt core + 20pt soft halo)
            ZStack {
                Circle()
                    .fill(dotColor.opacity(colorScheme == .dark ? 0.28 : 0.18))
                    .frame(width: 20, height: 20)
                    .blur(radius: 3)
                Circle()
                    .fill(dotColor)
                    .frame(width: 9, height: 9)
                    .shadow(color: dotColor.opacity(0.65), radius: 5)
            }
            .frame(width: 22, height: 22)

            VStack(alignment: .leading, spacing: 4) {
                Text(CNL10n.string(item.title))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(CNSurfaceTokens.primaryInk(for: colorScheme))
                    .lineLimit(1)
                Text(CNL10n.string(item.detail))
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(CNSurfaceTokens.secondaryInk(for: colorScheme))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if isFront {
                Button {
                    surfaceState.toastCenter.dismiss(id: item.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(CNSurfaceTokens.microLabelColor(for: colorScheme))
                        .padding(6)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(CNL10n.string("关闭通知"))
            }
        }
        .opacity(showsInnerContent ? 1.0 : 0.0)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            // High-opacity backing prevents ghosting from rear stacked cards.
            shape
                .fill(
                    visualSkin == .classic
                        ? CNSurfaceTokens.classicSurfaceFill(level: .l2Floating, scheme: colorScheme)
                        : (colorScheme == .dark
                            ? Color(red: 0.059, green: 0.071, blue: 0.102).opacity(0.95)
                            : Color.white.opacity(0.95))
                )
        }
        .cnGlassSurface(.l2Floating, cornerRadius: CNSurfaceTokens.cardRadius)
    }

    private func toneColor(for tone: CNToastItem.Tone) -> Color {
        switch tone {
        case .info:
            return CNSurfaceTokens.accent(for: colorScheme)
        case .success:
            return colorScheme == .dark
                ? Color(red: 0.376, green: 0.851, blue: 0.643) // #60D9A4 Emerald
                : Color(red: 0.145, green: 0.569, blue: 0.420)
        case .warning:
            return CNTheme.warning
        case .danger:
            return CNSurfaceTokens.danger(for: colorScheme)
        }
    }
}

import SwiftUI

/// Pro `.cosmic` overview stage — warm-obsidian minimal glass with `focalSafeInset`.
///
/// Anchors the compact bottom-left telemetry card deep inside the calm dark obsidian cloud sea:
/// - Adaptive `focalSafeInset` keeps standard (`>= 1200pt`) and narrow (`960x720`) windows completely clear
///   of the Gargantua arch and equatorial accretion sea (< 16% occlusion).
/// - Warm obsidian fill `rgba(10, 8, 6, 0.72)` with `0.5pt` `#DFA87F` copper hairline;
/// - Ink `#F3EDE4` / `#C9BFB2` (>= 10:1 contrast, zero dead-white blowout).
struct CosmicSovereignConsoleView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(SurfaceInteractionState.self) private var surfaceState: SurfaceInteractionState?

    let cpuText: String
    let memText: String
    let ssdText: String
    let reclaimableText: String
    let onOpenCleanup: () -> Void
    let onTriggerScan: () -> Void

    static let glassFill = CNSurfaceTokens.cosmicObsidianGlass
    static let glassOpacity: Double = 0.72
    static let copperHairline = CNSurfaceTokens.cosmicAmberGold.opacity(0.24)
    static let primaryInk = CNSurfaceTokens.cosmicPrimaryInk
    static let secondaryInk = CNSurfaceTokens.cosmicSecondaryInk
    static let copperAccent = CNSurfaceTokens.cosmicAmberGold
    static let champagneInk = CNSurfaceTokens.cosmicChampagne

    /// Computes safe bottom-left inset keeping the card clear of the BH focal region & floating dock.
    static func focalSafeInset(for containerSize: CGSize) -> EdgeInsets {
        let isNarrow = containerSize.width < 1100
        return EdgeInsets(
            top: 0,
            leading: isNarrow ? 16 : 22,
            bottom: isNarrow ? 76 : 84,
            trailing: 0
        )
    }

    private var isScanning: Bool {
        store.cleanupScanIsActive || store.phase.isBusy || surfaceState?.syntheticKunpengScanRadius != nil
    }

    private var scanButtonTitle: String {
        guard isScanning else { return CNL10n.string("立即扫描") }
        if let scanProgress {
            return "\(Int((scanProgress * 100).rounded()))%"
        }
        return CNL10n.string("请稍候")
    }

    /// Deterministic snapshot progress (`CLEANNEST_SNAPSHOT_KUNPENG_SCAN`) or `nil` for a live indeterminate ring.
    private var scanProgress: Double? {
        surfaceState?.syntheticKunpengScanRadius.map { min(1.0, max(0.06, $0)) }
    }

    var body: some View {
        GeometryReader { geo in
            let safeInset = Self.focalSafeInset(for: geo.size)
            let isCompact = geo.size.width < 1100
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                HStack(alignment: .bottom, spacing: 0) {
                    consoleCard(compact: isCompact)
                    Spacer(minLength: 0)
                }
                .padding(.leading, safeInset.leading)
                .padding(.bottom, safeInset.bottom)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
    }

    /// Fixed card width keeps the hero row, the three-metric grid and the action row on one balanced column
    /// (no ragged right-hand gap under a short metric row).
    static func cardWidth(compact: Bool) -> CGFloat { compact ? 284 : 316 }

    private func consoleCard(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 9 : 11) {
            HStack(spacing: 7) {
                Circle()
                    .fill(Self.copperAccent)
                    .frame(width: 5, height: 5)
                    .accessibilityHidden(true)
                Text(CNL10n.string(CNVisualSkin.cosmic.displayTitleKey))
                    .font(.system(size: compact ? 11 : 12, weight: .semibold))
                    .foregroundStyle(Self.secondaryInk)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }

            heroRow(compact: compact)

            Rectangle()
                .fill(Self.copperHairline)
                .frame(height: 0.5)
                .accessibilityHidden(true)

            HStack(alignment: .firstTextBaseline, spacing: 0) {
                metric(label: "CPU", value: cpuText, localize: false, compact: compact, alignment: .leading)
                metric(label: "内存", value: memText, compact: compact, alignment: .center)
                metric(label: "可用空间", value: ssdText, compact: compact, alignment: .trailing)
            }

            HStack(spacing: compact ? 10 : 12) {
                Button {
                    surfaceState?.liveKunpengScanStart = Date()
                    onTriggerScan()
                } label: {
                    HStack(spacing: 6) {
                        if isScanning {
                            CosmicScanRing(progress: scanProgress, size: compact ? 11 : 12, lineWidth: 2.0)
                        }
                        // The hero row already reads "正在扫描…"; the disabled button shows progress instead of
                        // repeating the same words twice in one card.
                        Text(scanButtonTitle)
                            .font(.system(size: compact ? 11 : 11.5, weight: .semibold))
                            .foregroundStyle(isScanning ? Self.champagneInk : Self.primaryInk)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, compact ? 6 : 7)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Self.copperAccent.opacity(isScanning ? 0.16 : 0.10))
                            .overlay(Capsule(style: .continuous).strokeBorder(Self.copperHairline, lineWidth: 0.5))
                    )
                    .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isScanning)

                Button(action: onOpenCleanup) {
                    Text(CNL10n.string("查看清理"))
                        .font(.system(size: compact ? 11 : 11.5, weight: .semibold))
                        .foregroundStyle(Color(red: 0.09, green: 0.06, blue: 0.04))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, compact ? 6 : 7)
                        .background(Capsule(style: .continuous).fill(Self.copperAccent))
                        .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(width: Self.cardWidth(compact: compact), alignment: .leading)
        .padding(.horizontal, compact ? 13 : 16)
        .padding(.vertical, compact ? 11 : 13)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Self.glassFill.opacity(reduceTransparency ? 0.96 : Self.glassOpacity))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Self.copperHairline, lineWidth: 0.5)
        )
        .accessibilityElement(children: .contain)
    }

    /// Primary visual row: reclaimable space as the hero figure, or a warm-gold progress ring while scanning.
    @ViewBuilder
    private func heroRow(compact: Bool) -> some View {
        HStack(alignment: .center, spacing: compact ? 10 : 12) {
            if isScanning {
                CosmicScanRing(progress: scanProgress, size: compact ? 30 : 34, lineWidth: 3.2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(CNL10n.string("正在扫描…"))
                        .font(.system(size: compact ? 17 : 19, weight: .semibold, design: .rounded))
                        .foregroundStyle(Self.champagneInk)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Text(CNL10n.string("只读检查可回收空间，不会删除任何文件"))
                        .font(.system(size: compact ? 10 : 10.5, weight: .medium))
                        .foregroundStyle(Self.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(CNL10n.string("可回收"))
                        .font(.system(size: compact ? 10 : 10.5, weight: .medium))
                        .foregroundStyle(Self.secondaryInk)
                        .lineLimit(1)
                    Text(reclaimableText)
                        .font(.system(size: compact ? 24 : 28, weight: .semibold, design: .rounded))
                        .foregroundStyle(Self.champagneInk)
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func metric(
        label: String,
        value: String,
        localize: Bool = true,
        compact: Bool,
        alignment: HorizontalAlignment = .leading
    ) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(localize ? CNL10n.string(label) : label)
                .font(.system(size: compact ? 9.5 : 10, weight: .medium))
                .foregroundStyle(Self.secondaryInk)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Text(value)
                .font(.system(size: compact ? 13 : 14.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Self.primaryInk)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
    }
}

/// Warm copper → amber → champagne scan ring. Determinate when a progress value is supplied,
/// otherwise a slow indeterminate sweep (paused when Reduce Motion is on).
struct CosmicScanRing: View {
    let progress: Double?
    var size: CGFloat = 32
    var lineWidth: CGFloat = 2.4
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: progress != nil || reduceMotion)) { timeline in
            let sweep = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
            let trimEnd = progress ?? 0.30
            let rotation = progress == nil && !reduceMotion ? sweep * 360 - 90 : -90
            let dotSize = lineWidth + 1.4
            let tipAngle = (rotation + trimEnd * 360.0) * .pi / 180.0
            let radius = size * 0.5
            ZStack {
                Circle()
                    .stroke(CNSurfaceTokens.cosmicChampagne.opacity(0.42), lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: trimEnd)
                    .stroke(
                        AngularGradient(
                            colors: [
                                CNSurfaceTokens.cosmicAmberGold,
                                CNSurfaceTokens.cosmicChampagne,
                                Color(red: 1.0, green: 0.98, blue: 0.93)
                            ],
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(360 * trimEnd)
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .shadow(color: CNSurfaceTokens.cosmicChampagne.opacity(0.75), radius: 3.0)
                    .rotationEffect(.degrees(rotation))
                if size >= 20 {
                    Circle()
                        .fill(Color(red: 1.0, green: 0.98, blue: 0.93))
                        .frame(width: dotSize, height: dotSize)
                        .shadow(color: CNSurfaceTokens.cosmicChampagne.opacity(0.85), radius: 3.0)
                        .offset(x: CGFloat(Foundation.cos(tipAngle)) * radius,
                                y: CGFloat(Foundation.sin(tipAngle)) * radius)
                }
            }
            .frame(width: size, height: size)
        }
        .accessibilityHidden(true)
    }
}

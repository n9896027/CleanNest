import AppKit
import Foundation
import SwiftUI

/// 44pt L2 glass hold-to-confirm capsule with living sinusoidal liquid wave fill.
/// - Hold duration: 1.2s; presses down to `scaleEffect(0.97)`.
/// - Liquid wave advances left -> right with 3pt sine wave crest driven by gated `TimelineView`.
/// - Color transitions smoothly from Ice Cyan to Danger Red (`#F87171`) in the final 15%.
/// - Releasing early rebounds with `CNMotion.liquid` (`spring(0.45, bounce: 0.25)`).
/// - Completion triggers `scale 1.04 -> 1.0`, `.sensoryFeedback(.success)`, and a one-shot rim glow flash.
/// - Accessibility: Reduce Motion uses linear flat fill; keyboard Return triggers `onKeyboardConfirm`;
///   VoiceOver action executes directly.
struct HoldToConfirmButton: View {
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var envContrast
    @Environment(LiveSurfaceGate.self) private var gate: LiveSurfaceGate?
    @Environment(SurfaceInteractionState.self) private var surfaceState: SurfaceInteractionState?

    let title: String
    var holdingTitle: String = "继续按住确认"
    var disabled: Bool = false
    var holdDuration: TimeInterval = 1.2
    var syntheticTime: Double? = nil
    var previewProgress: Double? = nil
    let onConfirmed: () -> Void
    var onKeyboardConfirm: (() -> Void)? = nil

    @State private var isPressing = false
    @State private var progress: Double = 0
    @State private var holdStartDate: Date?
    @State private var holdTask: Task<Void, Never>?
    @State private var completionPulseCount = 0
    @State private var completionScale: CGFloat = 1.0
    @State private var completionRimFlash: Double = 0.0

    private var isGateLive: Bool {
        gate?.isLive ?? true
    }

    private var isGateFrozen: Bool {
        gate?.mode == .frozen
    }

    private var effectiveFrameInterval: TimeInterval {
        gate?.preferredFrameInterval ?? (1.0 / 60.0)
    }

    private var effectiveProgress: Double {
        if let previewProgress {
            return min(1.0, max(0.0, previewProgress))
        }
        if let synthetic = surfaceState?.syntheticHoldProgress {
            return min(1.0, max(0.0, synthetic))
        }
        return progress
    }

    private var effectivePressing: Bool {
        if let previewProgress, previewProgress > 0.02 {
            return true
        }
        if surfaceState?.syntheticHoldProgress != nil {
            return surfaceState?.syntheticHoldPressing ?? false
        }
        return isPressing
    }

    private var isReduced: Bool {
        (surfaceState?.syntheticReduceMotion ?? reduceMotion) || (gate?.reduceMotionActive ?? false)
    }

    private var increasedContrast: Bool {
        surfaceState?.syntheticIncreaseContrast ?? (envContrast == .increased)
    }

    private var accent: Color {
        visualSkin == .classic
            ? CNSurfaceTokens.classicPrimaryAccent(for: colorScheme)
            : CNSurfaceTokens.accent(for: colorScheme)
    }

    private var danger: Color {
        CNSurfaceTokens.danger(for: colorScheme)
    }

    private var dangerBlendFactor: Double {
        let p = effectiveProgress
        guard p > 0.85 else { return 0 }
        let linear = min(1.0, max(0.0, (p - 0.85) / 0.15))
        // Non-linear ease-out entry avoids muddy slate midpoints by saturating cleanly into Coral Red.
        return pow(linear, 0.42)
    }

    private var activeFillColor: Color {
        let k = dangerBlendFactor
        if k <= 0.001 {
            return accent
        }
        return interpolateVibrantColor(from: accent, to: danger, t: k)
    }

    private var resolvedSyntheticTime: Double? {
        syntheticTime ?? surfaceState?.syntheticTime
    }

    private var foregroundInkColor: Color {
        if disabled {
            return colorScheme == .dark
                ? Color.white.opacity(increasedContrast ? 0.64 : 0.50)
                : Color(red: 0.10, green: 0.11, blue: 0.14).opacity(increasedContrast ? 0.72 : 0.62)
        }
        return colorScheme == .dark
            ? Color(red: 1.0, green: 0.88, blue: 0.88)
            : Color(red: 0.68, green: 0.15, blue: 0.14)
    }

    private var labelContent: some View {
        // Single high-contrast foreground text (never split-colored across the fill edge)
        HStack(spacing: 8) {
            Image(systemName: effectiveProgress >= 0.85 ? "exclamationmark.triangle.fill" : "trash")
                .font(.system(size: 13, weight: .semibold))
            Text(effectivePressing && effectiveProgress > 0.02 ? CNL10n.string(holdingTitle) : CNL10n.string(title))
                .font(.system(size: 13.5, weight: .semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            if effectiveProgress > 0.02 {
                Text("\(Int((effectiveProgress * 100).rounded()))%")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .fixedSize(horizontal: true, vertical: false)
                    .opacity(0.90)
            }
        }
        .foregroundStyle(foregroundInkColor)
        .padding(.horizontal, 20)
    }

    @ViewBuilder
    private var capsuleBackgroundLayer: some View {
        if disabled {
            let fillColor: Color = colorScheme == .dark
                ? Color(red: 0.036, green: 0.041, blue: 0.056)
                : Color(red: 0.18, green: 0.17, blue: 0.15).opacity(0.055)
            Capsule().fill(fillColor)
        } else {
            let baseColor: Color = colorScheme == .dark
                ? Color(red: 0.140, green: 0.062, blue: 0.075).opacity(0.94)
                : Color.white.opacity(0.92)
            let tintOpacity: Double = colorScheme == .dark
                ? (increasedContrast ? 0.24 : 0.14)
                : (increasedContrast ? 0.16 : 0.09)
            ZStack {
                Capsule().fill(baseColor)
                Capsule().fill(danger.opacity(tintOpacity))
            }
        }
    }

    private var anchorRecorderLayer: some View {
        GeometryReader { geo in
            let f = geo.frame(in: .named("cn.window"))
            Color.clear
                .onAppear { surfaceState?.recordedAnchors["cleanup.holdButton"] = CGPoint(x: f.midX, y: f.midY) }
                .onChange(of: f) { _, nf in surfaceState?.recordedAnchors["cleanup.holdButton"] = CGPoint(x: nf.midX, y: nf.midY) }
        }
    }

    @ViewBuilder
    private var capsuleOverlayLayer: some View {
        if disabled {
            let strokeColor: Color = colorScheme == .dark
                ? Color.white.opacity(increasedContrast ? 0.22 : 0.12)
                : Color(red: 0.22, green: 0.20, blue: 0.18).opacity(increasedContrast ? 0.26 : 0.16)
            Capsule()
                .strokeBorder(strokeColor, lineWidth: increasedContrast ? 1.1 : 1.0)
                .allowsHitTesting(false)
        } else {
            // Restrained coral danger optical rim + active/completion glow flash
            let rimColors: [Color] = (effectivePressing || completionRimFlash > 0.05)
                ? [activeFillColor.opacity(0.88), activeFillColor.opacity(0.48)]
                : [
                    danger.opacity(increasedContrast ? 0.85 : 0.56),
                    danger.opacity(increasedContrast ? 0.55 : 0.24)
                ]
            let rimWidth: CGFloat = completionRimFlash > 0.05 ? 1.8 : (increasedContrast ? 1.65 : 1.15)
            Capsule()
                .strokeBorder(
                    LinearGradient(colors: rimColors, startPoint: .top, endPoint: .bottom),
                    lineWidth: rimWidth
                )
                .shadow(
                    color: activeFillColor.opacity(completionRimFlash * 0.75),
                    radius: completionRimFlash > 0.05 ? 12 : 0
                )
                .allowsHitTesting(false)
        }
    }

    var body: some View {
        let isWaveActive = isGateLive && !isReduced && effectiveProgress > 0.005 && effectiveProgress < 0.999

        ZStack {
            // Liquid fill layer clipped to capsule
            if let synthetic = resolvedSyntheticTime {
                liquidFillLayer(phase: synthetic * 5.2, isReduced: isReduced)
            } else {
                TimelineView(
                    .animation(
                        minimumInterval: effectiveFrameInterval,
                        paused: isGateFrozen || !isWaveActive
                    )
                ) { timeline in
                    let phase = isWaveActive ? timeline.date.timeIntervalSinceReferenceDate * 5.2 : 0
                    liquidFillLayer(phase: phase, isReduced: isReduced)
                }
            }

            labelContent
        }
        .frame(width: 256, height: 44)
        .clipShape(Capsule())
        .background { capsuleBackgroundLayer }
        .background { anchorRecorderLayer }
        .overlay { capsuleOverlayLayer }
        .scaleEffect(disabled ? 1.0 : (effectivePressing ? 0.97 : completionScale))
        .animation(
            gate.flatMap { CNMotion.resolved(CNMotion.snap, gate: $0, reduceMotion: reduceMotion) },
            value: effectivePressing
        )
        .contentShape(Capsule())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard !disabled, surfaceState?.syntheticHoldProgress == nil else { return }
                    let withinBounds = value.location.y >= -18 && value.location.y <= 62
                        && value.location.x >= -24 && value.location.x <= 360
                    if withinBounds {
                        if !isPressing {
                            beginHold()
                        }
                    } else if isPressing {
                        cancelHold()
                    }
                }
                .onEnded { _ in
                    guard surfaceState?.syntheticHoldProgress == nil else { return }
                    if isPressing {
                        cancelHold()
                    }
                }
        )
        .focusable(!disabled)
        .onKeyPress(.return) {
            guard !disabled else { return .ignored }
            if let onKeyboardConfirm {
                onKeyboardConfirm()
            } else {
                onConfirmed()
            }
            return .handled
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(CNL10n.string(title))
        .accessibilityHint(CNL10n.string("按住 1.2 秒执行，或使用键盘回车打开确认对话框"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            guard !disabled else { return }
            onConfirmed()
        }
        .sensoryFeedback(.success, trigger: completionPulseCount)
        .onChange(of: surfaceState?.syntheticHoldCompletedPulse) { _, newValue in
            guard (newValue ?? 0) > 0 else { return }
            triggerCompletionFeedback(invokeCallback: false)
        }
        .onDisappear {
            holdTask?.cancel()
            holdTask = nil
        }
    }

    @ViewBuilder
    private func liquidFillLayer(phase: Double, isReduced: Bool) -> some View {
        let p = effectiveProgress
        if p > 0.001 {
            Canvas(opaque: false, rendersAsynchronously: false) { context, size in
                let fillWidth = size.width * p
                let color = activeFillColor
                let dangerK = dangerBlendFactor
                let baseOpacity: Double = colorScheme == .dark ? 0.42 : 0.30
                let fillOpacity: Double = baseOpacity + dangerK * (colorScheme == .dark ? 0.16 : 0.12)

                if isReduced || p >= 0.995 || visualSkin == .classic {
                    let rect = CGRect(x: 0, y: 0, width: fillWidth, height: size.height)
                    context.fill(
                        Path(rect),
                        with: .linearGradient(
                            Gradient(colors: (dangerK > 0.15 || visualSkin == .classic)
                                ? [color.opacity(fillOpacity * 0.78), color.opacity(fillOpacity)]
                                : [
                                    CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(fillOpacity * 0.82),
                                    CNSurfaceTokens.auroraIce(for: colorScheme).opacity(fillOpacity * 0.94),
                                    CNSurfaceTokens.auroraIndigo(for: colorScheme).opacity(fillOpacity)
                                ]),
                            startPoint: CGPoint(x: 0, y: size.height * 0.5),
                            endPoint: CGPoint(x: max(1, fillWidth), y: size.height * 0.5)
                        )
                    )
                } else {
                    // Broad, smooth low-frequency aurora liquid meniscus curve: zero kinks or corner hooks.
                    let steps = 64
                    let primaryAmp: CGFloat = 3.2
                    let harmonicAmp: CGFloat = 0.65
                    let waveX: (CGFloat) -> CGFloat = { frac in
                        let primary = Foundation.sin(Double(frac) * .pi * 0.92 + Double(phase) * 0.55) * Double(primaryAmp)
                        let harmonic = Foundation.sin(Double(frac) * .pi * 1.65 - Double(phase) * 0.35) * Double(harmonicAmp)
                        let edgeTaper = 0.72 + 0.28 * Foundation.sin(Double(frac) * .pi)
                        let offset = (primary + harmonic) * edgeTaper
                        return max(2, min(size.width - 2, fillWidth + CGFloat(offset)))
                    }

                    var wavePath = Path()
                    wavePath.move(to: CGPoint(x: 0, y: size.height))
                    wavePath.addLine(to: CGPoint(x: 0, y: 0))
                    wavePath.addLine(to: CGPoint(x: waveX(0), y: 0))

                    for step in 1...steps {
                        let frac = CGFloat(step) / CGFloat(steps)
                        let y = size.height * frac
                        wavePath.addLine(to: CGPoint(x: waveX(frac), y: y))
                    }

                    wavePath.addLine(to: CGPoint(x: 0, y: size.height))
                    wavePath.closeSubpath()

                    let waveGradientColors: [Color] = dangerK > 0.15
                        ? [color.opacity(fillOpacity * 0.74), color.opacity(fillOpacity)]
                        : [
                            CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(fillOpacity * 0.78),
                            CNSurfaceTokens.auroraIce(for: colorScheme).opacity(fillOpacity * 0.92),
                            CNSurfaceTokens.auroraIndigo(for: colorScheme).opacity(fillOpacity)
                        ]

                    context.fill(
                        wavePath,
                        with: .linearGradient(
                            Gradient(colors: waveGradientColors),
                            startPoint: CGPoint(x: 0, y: size.height * 0.5),
                            endPoint: CGPoint(x: max(1, fillWidth + primaryAmp), y: size.height * 0.5)
                        )
                    )

                    // Silky 1.4pt leading meniscus highlight fading smoothly into top/bottom capsule walls.
                    var edgeHighlight = Path()
                    for step in 0...steps {
                        let frac = CGFloat(step) / CGFloat(steps)
                        let pt = CGPoint(x: waveX(frac), y: size.height * frac)
                        if step == 0 {
                            edgeHighlight.move(to: pt)
                        } else {
                            edgeHighlight.addLine(to: pt)
                        }
                    }
                    let edgeAlpha: Double = colorScheme == .dark ? 0.82 : 0.65
                    let crestColor = dangerK > 0.15 ? color : CNSurfaceTokens.auroraViolet(for: colorScheme)
                    context.stroke(
                        edgeHighlight,
                        with: .linearGradient(
                            Gradient(stops: [
                                .init(color: crestColor.opacity(0.0), location: 0.0),
                                .init(color: (dangerK > 0.15 ? color : CNSurfaceTokens.auroraIce(for: colorScheme)).opacity(edgeAlpha), location: 0.20),
                                .init(color: crestColor.opacity(edgeAlpha), location: 0.80),
                                .init(color: crestColor.opacity(0.0), location: 1.0)
                            ]),
                            startPoint: CGPoint(x: fillWidth, y: 0),
                            endPoint: CGPoint(x: fillWidth, y: size.height)
                        ),
                        style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round)
                    )
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func beginHold() {
        holdTask?.cancel()
        isPressing = true
        holdStartDate = Date()
        let duration = max(0.3, holdDuration)

        holdTask = Task { @MainActor in
            let stepNanos: UInt64 = 16_000_000 // ~60Hz update while actively holding
            while !Task.isCancelled && isPressing {
                guard let start = holdStartDate else { break }
                let elapsed = Date().timeIntervalSince(start)
                let next = min(1.0, max(0.0, elapsed / duration))
                progress = next
                if next >= 1.0 {
                    isPressing = false
                    triggerCompletionFeedback(invokeCallback: true)
                    return
                }
                try? await Task.sleep(nanoseconds: stepNanos)
            }
        }
    }

    private func cancelHold() {
        holdTask?.cancel()
        holdTask = nil
        isPressing = false
        holdStartDate = nil

        if let anim = gate.flatMap({ CNMotion.resolved(CNMotion.liquid, gate: $0, reduceMotion: reduceMotion) }) {
            withAnimation(anim) {
                progress = 0
            }
        } else {
            progress = 0
        }
    }

    private func triggerCompletionFeedback(invokeCallback: Bool) {
        completionPulseCount += 1
        if invokeCallback {
            onConfirmed()
        }
        if let anim = gate.flatMap({ CNMotion.resolved(CNMotion.snap, gate: $0, reduceMotion: reduceMotion) }) {
            withAnimation(anim) {
                completionScale = 1.04
                completionRimFlash = 1.0
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(160))
                withAnimation(gate.flatMap { CNMotion.resolved(CNMotion.glide, gate: $0, reduceMotion: reduceMotion) }) {
                    completionScale = 1.0
                }
                try? await Task.sleep(for: .milliseconds(260))
                withAnimation(.easeOut(duration: 0.35)) {
                    completionRimFlash = 0.0
                    if surfaceState?.syntheticHoldProgress == nil {
                        progress = 0
                    }
                }
            }
        } else {
            completionScale = 1.0
            completionRimFlash = 0.0
            if surfaceState?.syntheticHoldProgress == nil {
                progress = 0
            }
        }
    }

    private func interpolateVibrantColor(from: Color, to: Color, t: Double) -> Color {
        let c1 = NSColor(from).usingColorSpace(.sRGB) ?? .systemTeal
        let c2 = NSColor(to).usingColorSpace(.sRGB) ?? .systemRed
        let k = CGFloat(min(1, max(0, t)))
        // Pass through a vivid warm coral-amber inflection instead of complementary gray midpoint.
        if k < 0.35 {
            let u = k / 0.35
            let warmMidR: CGFloat = 0.94
            let warmMidG: CGFloat = 0.50
            let warmMidB: CGFloat = 0.46
            return Color(
                red: Double(c1.redComponent + (warmMidR - c1.redComponent) * u),
                green: Double(c1.greenComponent + (warmMidG - c1.greenComponent) * u),
                blue: Double(c1.blueComponent + (warmMidB - c1.blueComponent) * u)
            )
        } else {
            let u = (k - 0.35) / 0.65
            let warmMidR: CGFloat = 0.94
            let warmMidG: CGFloat = 0.50
            let warmMidB: CGFloat = 0.46
            return Color(
                red: Double(warmMidR + (c2.redComponent - warmMidR) * u),
                green: Double(warmMidG + (c2.greenComponent - warmMidG) * u),
                blue: Double(warmMidB + (c2.blueComponent - warmMidB) * u)
            )
        }
    }
}

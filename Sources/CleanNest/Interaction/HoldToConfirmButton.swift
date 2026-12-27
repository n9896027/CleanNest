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
    @State private var stardustBurstStart: Date?
    @State private var stardustBurstTask: Task<Void, Never>?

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

    private var effectiveBurstProgress: Double? {
        if let synthetic = surfaceState?.syntheticCleanupBurstProgress {
            return min(1.0, max(0.0, synthetic))
        }
        return nil
    }

    var body: some View {
        let isWaveActive = isGateLive && !isReduced && effectiveProgress > 0.005 && effectiveProgress < 0.999
        let isAuroraGravityActive = (visualSkin == .aurora) && !isReduced && (
            effectivePressing
                || effectiveProgress > 0.02
                || stardustBurstStart != nil
                || effectiveBurstProgress != nil
        )

        ZStack {
            // Aurora-only: Centripetal gravity charge vortex (holding) & 144-particle stardust disintegration burst (completed).
            if isAuroraGravityActive {
                auroraParticleFieldLayer(isWaveActive: isWaveActive)
                    .allowsHitTesting(false)
            }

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
            .cnLiquidGlassLens(isCapsule: true, intensity: effectivePressing ? 1.25 : 0.90)
        }
        .frame(width: 256, height: 44)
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
            stardustBurstTask?.cancel()
            stardustBurstTask = nil
        }
    }

    @ViewBuilder
    private func auroraParticleFieldLayer(isWaveActive: Bool) -> some View {
        let charge = effectiveProgress
        let burstOverride = effectiveBurstProgress
        let activeBurstStart = stardustBurstStart
        let isLiveAnimation = isGateLive && !isGateFrozen && (isWaveActive || activeBurstStart != nil)

        if let synthetic = resolvedSyntheticTime {
            auroraGravityAndBurstCanvas(
                phase: synthetic,
                chargeProgress: charge,
                burstProgress: burstOverride
            )
            .frame(width: 560, height: 220)
            .mask {
                // Soft vignette mask guarantees rings & particles feather smoothly before touching
                // the window's right or top edges (zero hard vertical/horizontal edge clipping).
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .black, location: 0.08),
                        .init(color: .black, location: 0.72),
                        .init(color: .clear, location: 0.775),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isLiveAnimation)) { timeline in
                let now = timeline.date
                let computedBurst: Double? = activeBurstStart.map { start in
                    min(1.0, max(0.0, now.timeIntervalSince(start) / 1.15))
                }
                auroraGravityAndBurstCanvas(
                    phase: now.timeIntervalSinceReferenceDate,
                    chargeProgress: charge,
                    burstProgress: burstOverride ?? computedBurst
                )
            }
            .frame(width: 560, height: 220)
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .black, location: 0.08),
                        .init(color: .black, location: 0.72),
                        .init(color: .clear, location: 0.775),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
        }
    }

    private func auroraGravityAndBurstCanvas(
        phase: Double,
        chargeProgress: Double,
        burstProgress: Double?
    ) -> some View {
        let isDark = (colorScheme == .dark)
        let palette: [Color] = [
            CNSurfaceTokens.auroraEmerald(for: colorScheme),
            CNSurfaceTokens.auroraIce(for: colorScheme),
            CNSurfaceTokens.auroraIndigo(for: colorScheme),
            CNSurfaceTokens.auroraAmber(for: colorScheme),
            CNSurfaceTokens.auroraRose(for: colorScheme)
        ]

        return Canvas(opaque: false, rendersAsynchronously: false) { context, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            // Keep right-side aurora halos strictly inside the right window margin (capsule half-width 128pt + ~22pt).
            let maxRightOffset: CGFloat = 148.0

            // 1. Centripetal Gravity Well Vortex while holding (96 spiraling aurora particles collapsing inward)
            if chargeProgress > 0.02 {
                let pullIntensity = min(1.0, chargeProgress)
                let vortexGlowRect = CGRect(
                    x: center.x - 156,
                    y: center.y - 36,
                    width: 298,
                    height: 72
                )
                context.fill(
                    Path(ellipseIn: vortexGlowRect),
                    with: .radialGradient(
                        Gradient(colors: [
                            CNSurfaceTokens.auroraIce(for: colorScheme).opacity((isDark ? 0.30 : 0.16) * pullIntensity),
                            CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity((isDark ? 0.18 : 0.10) * pullIntensity),
                            Color.clear
                        ]),
                        center: center,
                        startRadius: 16,
                        endRadius: 148
                    )
                )

                let particleCount = 96
                for idx in 0..<particleCount {
                    let seed = Double(idx)
                    let hashA = (Foundation.sin(seed * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1.0)
                    let hashB = (Foundation.sin(seed * 78.233) * 19341.231).truncatingRemainder(dividingBy: 1.0)
                    let u = abs(hashA)
                    let v = abs(hashB)

                    // Continuous inward spiral cycle accelerated by chargeProgress
                    let speed = 0.55 + u * 0.65 + pullIntensity * 1.15
                    let cycle = (phase * speed + v).truncatingRemainder(dividingBy: 1.0)
                    let invProgress = 1.0 - cycle
                    let baseAngle = u * Double.pi * 2.0
                    let spiralTwist = cycle * (2.6 + pullIntensity * 3.0) * (idx % 2 == 0 ? 1.0 : -1.0)
                    let theta = baseAngle + spiralTwist
                    let cosT = Foundation.cos(theta)
                    let sinT = Foundation.sin(theta)
                    // Compress outward reach on the right side so spiraling streams stay cleanly inside the window border.
                    let rightScale = cosT > 0 ? 0.54 : 1.0
                    let radiusX = 108.0 + invProgress * (142.0 * rightScale * (0.65 + u * 0.45))
                    let radiusY = 25.0 + invProgress * (78.0 * (0.60 + v * 0.50))

                    let rawPx = center.x + CGFloat(cosT * radiusX)
                    let px = min(center.x + maxRightOffset, rawPx)
                    // Keep gravity spiral particles strictly above the secondary action text below the capsule.
                    let rawPy = center.y + CGFloat(sinT * radiusY)
                    let py = min(center.y + 22.0, rawPy)

                    // Trailing velocity streak pointing along spiral tangent toward capsule center
                    let prevTheta = theta - 0.18 * (idx % 2 == 0 ? 1.0 : -1.0)
                    let tailX = min(center.x + maxRightOffset, center.x + CGFloat(Foundation.cos(prevTheta) * (radiusX + 10.0)))
                    let tailY = min(center.y + 22.0, center.y + CGFloat(Foundation.sin(prevTheta) * (radiusY + 6.0)))

                    // Smooth alpha attenuation near the lower clearance boundary and right window margin.
                    let lowerGuard = rawPy > center.y + 14.0
                        ? max(0.0, 1.0 - Double((rawPy - (center.y + 14.0)) / 14.0))
                        : 1.0
                    let rightGuard = rawPx > center.x + 122.0
                        ? max(0.0, 1.0 - Double((rawPx - (center.x + 122.0)) / 24.0))
                        : 1.0
                    let alpha = Foundation.sin(cycle * Double.pi) * (0.48 + 0.52 * pullIntensity) * (isDark ? 0.95 : 0.72) * lowerGuard * rightGuard
                    guard alpha > 0.02 else { continue }
                    let color = palette[idx % palette.count]

                    var streak = Path()
                    streak.move(to: CGPoint(x: tailX, y: tailY))
                    streak.addLine(to: CGPoint(x: px, y: py))
                    context.stroke(
                        streak,
                        with: .color(color.opacity(alpha * 0.62)),
                        style: StrokeStyle(lineWidth: idx % 3 == 0 ? 1.6 : 1.0, lineCap: .round)
                    )

                    let r: CGFloat = (idx % 4 == 0) ? 2.4 : 1.5
                    let dotRect = CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)
                    context.fill(
                        Path(ellipseIn: dotRect),
                        with: .color((isDark ? Color.white : color).opacity(alpha))
                    )
                }
            }

            // 2. Stardust Disintegration Burst & Liberated Space Stream on release/completion (144 GPU-styled motes)
            if let burst = burstProgress, burst > 0.005, burst < 0.995 {
                let easeOut = 1.0 - Foundation.pow(1.0 - burst, 2.4)
                let fade = Foundation.pow(1.0 - burst, 1.35)

                // Asymmetric expanding shockwave ring: sweeps generously leftward toward the hero metric
                // while keeping its right-most arc smoothly closed inside the right window margin.
                let waveLeft = 142.0 + easeOut * 116.0
                let waveRight = 128.0 + easeOut * 16.0
                let waveRY = 24.0 + easeOut * 68.0
                let waveRect = CGRect(
                    x: center.x - CGFloat(waveLeft),
                    y: center.y - CGFloat(waveRY),
                    width: CGFloat(waveLeft + waveRight),
                    height: CGFloat(waveRY * 2.0)
                )
                context.stroke(
                    Path(ellipseIn: waveRect),
                    with: .color(CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(fade * (isDark ? 0.80 : 0.52))),
                    lineWidth: CGFloat(3.0 * (1.0 - burst * 0.55))
                )
                context.stroke(
                    Path(ellipseIn: waveRect.insetBy(dx: 5, dy: 4)),
                    with: .color(CNSurfaceTokens.auroraIce(for: colorScheme).opacity(fade * (isDark ? 0.65 : 0.42))),
                    lineWidth: CGFloat(1.5 * (1.0 - burst * 0.4))
                )

                // 144 exploding stardust motes + luminous traction ribbons streaming toward left-top hero readout
                let burstCount = 144
                for idx in 0..<burstCount {
                    let seed = Double(idx + 17)
                    let h1 = abs((Foundation.sin(seed * 27.13) * 43758.5453).truncatingRemainder(dividingBy: 1.0))
                    let h2 = abs((Foundation.sin(seed * 91.77) * 19341.231).truncatingRemainder(dividingBy: 1.0))
                    let h3 = abs((Foundation.sin(seed * 53.41) * 31415.926).truncatingRemainder(dividingBy: 1.0))

                    let color = palette[idx % palette.count]
                    let isStreamParticle = (idx % 5 == 0)

                    let px: CGFloat
                    let py: CGFloat
                    let tx: CGFloat
                    let ty: CGFloat

                    if isStreamParticle {
                        // Curved energy stream flowing from button toward left hero metric readout
                        let u = min(1.0, burst * (0.85 + h1 * 0.45))
                        let startX = center.x + CGFloat((h2 - 0.5) * 130.0)
                        let startY = center.y + CGFloat((h3 - 0.5) * 24.0)
                        let ctrlX = center.x - 135.0
                        let ctrlY = center.y - CGFloat(55.0 + h1 * 52.0)
                        let endX: CGFloat = 24.0 + CGFloat(h2 * 40.0)
                        let endY: CGFloat = 28.0 + CGFloat(h3 * 28.0)

                        let inv = 1.0 - u
                        px = CGFloat(inv * inv) * startX + CGFloat(2.0 * inv * u) * ctrlX + CGFloat(u * u) * endX
                        py = CGFloat(inv * inv) * startY + CGFloat(2.0 * inv * u) * ctrlY + CGFloat(u * u) * endY

                        let uPrev = max(0.0, u - 0.08)
                        let invP = 1.0 - uPrev
                        tx = CGFloat(invP * invP) * startX + CGFloat(2.0 * invP * uPrev) * ctrlX + CGFloat(uPrev * uPrev) * endX
                        ty = CGFloat(invP * invP) * startY + CGFloat(2.0 * invP * uPrev) * ctrlY + CGFloat(uPrev * uPrev) * endY
                    } else {
                        // Radial stardust disintegration explosion biased upward/leftward away from lower links & right edge
                        let angle = h1 * Double.pi * 2.0
                        let cosA = Foundation.cos(angle)
                        let sinA = Foundation.sin(angle)
                        let dist = (26.0 + h2 * 182.0) * easeOut
                        let rightScale = cosA > 0 ? 0.36 : 1.0
                        let originOffsetX = (h3 - 0.5) * 180.0
                        let originOffsetY = (h2 - 0.5) * 18.0
                        let liftY = -burst * (36.0 + h1 * 48.0)

                        px = min(center.x + maxRightOffset, center.x + CGFloat(originOffsetX + cosA * dist * rightScale))
                        py = min(center.y + 20.0, center.y + CGFloat(originOffsetY + sinA * dist * 0.44 + liftY))

                        let prevDist = max(0.0, dist - (14.0 + h2 * 16.0))
                        tx = min(center.x + maxRightOffset, center.x + CGFloat(originOffsetX + cosA * prevDist * rightScale))
                        ty = min(center.y + 20.0, center.y + CGFloat(originOffsetY + sinA * prevDist * 0.44 + liftY * 0.85))
                    }

                    let lowerClear = py > center.y + 12.0
                        ? max(0.0, 1.0 - Double((py - (center.y + 12.0)) / 10.0))
                        : 1.0
                    let rightClear = px > center.x + 124.0
                        ? max(0.0, 1.0 - Double((px - (center.x + 124.0)) / 24.0))
                        : 1.0
                    let particleAlpha = fade * (0.58 + 0.42 * h3) * (isDark ? 1.0 : 0.82) * lowerClear * rightClear
                    guard particleAlpha > 0.02 else { continue }
                    var tail = Path()
                    tail.move(to: CGPoint(x: tx, y: ty))
                    tail.addLine(to: CGPoint(x: px, y: py))
                    context.stroke(
                        tail,
                        with: .color(color.opacity(particleAlpha * 0.68)),
                        style: StrokeStyle(lineWidth: isStreamParticle ? 2.0 : 1.3, lineCap: .round)
                    )

                    let r: CGFloat = isStreamParticle ? 2.8 : (h3 > 0.72 ? 2.3 : 1.45)
                    let haloRect = CGRect(x: px - r * 2.1, y: py - r * 2.1, width: r * 4.2, height: r * 4.2)
                    context.fill(
                        Path(ellipseIn: haloRect),
                        with: .color(color.opacity(particleAlpha * (isDark ? 0.34 : 0.22)))
                    )
                    let coreRect = CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)
                    context.fill(
                        Path(ellipseIn: coreRect),
                        with: .color((isDark ? Color.white : color).opacity(particleAlpha))
                    )
                }
            }
        }
        .accessibilityHidden(true)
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
                surfaceState?.liveHoldChargeProgress = next
                if next >= 1.0 {
                    isPressing = false
                    surfaceState?.liveHoldChargeProgress = 0.0
                    let now = Date()
                    surfaceState?.liveJetBurstStart = now
                    surfaceState?.liveKunpengCollapseStart = now
                    surfaceState?.liveKunpengSurgeStart = now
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
        surfaceState?.liveHoldChargeProgress = 0.0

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
        if visualSkin == .aurora && !isReduced && isGateLive {
            stardustBurstStart = Date()
            stardustBurstTask?.cancel()
            stardustBurstTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1200))
                guard !Task.isCancelled else { return }
                stardustBurstStart = nil
            }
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

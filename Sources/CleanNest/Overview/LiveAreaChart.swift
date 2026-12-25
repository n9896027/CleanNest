import AppKit
import Charts
import Foundation
import QuartzCore
import SwiftUI

struct LiveAreaPoint: Identifiable, Equatable {
    let id: Int
    let label: String
    let value: Double
}

/// Overview luminous area waveform (last 60 minutes of disk/memory pressure).
/// - Swift Charts `AreaMark` (`LinearGradient(accent α0.35 -> α0)`) + `LineMark` (1.5pt, `.catmullRom`).
/// - Chart body is strictly static between data updates (0% idle/live layout churn);
///   the latest point's 6pt breathing pulse runs in a lightweight GPU-composited Core Animation layer
///   strictly gated by `LiveSurfaceGate` (`layer.speed = 0` when frozen).
/// - Smoothly shifts left via `spring(duration: 0.5, bounce: 0)` when new points append.
struct LiveAreaChart: View {
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(LiveSurfaceGate.self) private var gate
    @Environment(SurfaceInteractionState.self) private var surfaceState

    let title: String
    let currentReadout: String
    let points: [LiveAreaPoint]
    var syntheticTime: Double? = nil

    private var resolvedSyntheticTime: Double? {
        syntheticTime ?? surfaceState.syntheticTime
    }

    private var accent: Color {
        visualSkin == .classic
            ? CNSurfaceTokens.classicPrimaryAccent(for: colorScheme)
            : CNSurfaceTokens.accent(for: colorScheme)
    }

    private var highlight: Color {
        CNSurfaceTokens.scanHighlight(for: colorScheme)
    }

    private var yDomain: ClosedRange<Double> {
        let values = points.map(\.value)
        let maxVal = max(values.max() ?? 100, 35)
        let upper = min(100, max(maxVal * 1.18, 45))
        return 0...upper
    }

    var body: some View {
        let lastPoint = points.last
        let isClassic = (visualSkin == .classic)
        let isPulsing = !isClassic && gate.isLive && !reduceMotion && !gate.reduceMotionActive

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .cnMicroLabel(colorScheme)
                Spacer(minLength: 8)
                Text(currentReadout)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(accent)
                    .monospacedDigit()
            }

            Chart {
                ForEach(points) { point in
                    AreaMark(
                        x: .value("T", point.id),
                        yStart: .value("Base", 0),
                        yEnd: .value("Value", point.value)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(
                        isClassic
                            ? LinearGradient(
                                colors: [
                                    accent.opacity(colorScheme == .dark ? 0.16 : 0.11),
                                    Color.clear
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            : LinearGradient(
                                colors: [
                                    CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(colorScheme == .dark ? 0.30 : 0.22),
                                    CNSurfaceTokens.auroraIce(for: colorScheme).opacity(colorScheme == .dark ? 0.22 : 0.15),
                                    CNSurfaceTokens.auroraIndigo(for: colorScheme).opacity(colorScheme == .dark ? 0.10 : 0.06),
                                    Color.clear
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                    )

                    LineMark(
                        x: .value("T", point.id),
                        y: .value("Value", point.value)
                    )
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 1.65, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(
                        isClassic
                            ? LinearGradient(colors: [accent, accent], startPoint: .leading, endPoint: .trailing)
                            : CNSurfaceTokens.auroraChartLineGradient(for: colorScheme)
                    )
                }

                if let lastPoint {
                    PointMark(
                        x: .value("T", lastPoint.id),
                        y: .value("Value", lastPoint.value)
                    )
                    .symbol {
                        ZStack {
                            if !isClassic {
                                if let synthetic = resolvedSyntheticTime {
                                    let phase = gate.isLive ? (0.5 + 0.5 * Foundation.sin(Double(synthetic) * 2.4)) : 0.5
                                    Circle()
                                        .fill(accent.opacity((0.25 + phase * 0.45) * 0.45))
                                        .frame(width: 12 + phase * 6, height: 12 + phase * 6)
                                        .blur(radius: 3)
                                } else {
                                    CoreAnimationPulseRing(
                                        color: accent,
                                        isActive: isPulsing
                                    )
                                    .frame(width: 20, height: 20)
                                }
                            }
                            Circle()
                                .fill(isClassic ? accent : (colorScheme == .dark ? Color.white : accent))
                                .frame(width: 6, height: 6)
                                .shadow(color: isClassic ? .clear : accent.opacity(0.75), radius: 6)
                        }
                    }
                }
            }
            .chartXAxis(.hidden)
            .chartYScale(domain: yDomain)
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 2)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 4]))
                        .foregroundStyle(
                            colorScheme == .dark
                                ? Color.white.opacity(0.06)
                                : Color.black.opacity(0.06)
                        )
                    AxisValueLabel {
                        if let num = value.as(Double.self) {
                            Text("\(Int(num.rounded()))%")
                                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(CNSurfaceTokens.microLabelColor(for: colorScheme))
                        }
                    }
                }
            }
            .chartPlotStyle { plot in
                plot.background(Color.clear)
            }
            .animation(
                CNMotion.resolved(CNMotion.chartShift, gate: gate, reduceMotion: reduceMotion),
                value: points
            )
            .frame(height: 82)
            .accessibilityLabel(CNL10n.format("%@ %@", title, currentReadout))
        }
    }
}

/// Zero-CPU GPU-composited Core Animation breathing halo for the chart's latest PointMark.
private struct CoreAnimationPulseRing: NSViewRepresentable {
    let color: Color
    let isActive: Bool

    func makeNSView(context: Context) -> PulseRingNSView {
        PulseRingNSView()
    }

    func updateNSView(_ view: PulseRingNSView, context: Context) {
        view.configure(color: NSColor(color), isActive: isActive)
    }
}

@MainActor
private final class PulseRingNSView: NSView {
    private let haloLayer = CAShapeLayer()
    private var installed = false
    private var currentlyActive = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer = CALayer()
        layer?.addSublayer(haloLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        haloLayer.frame = bounds
        haloLayer.path = CGPath(ellipseIn: bounds.insetBy(dx: 4, dy: 4), transform: nil)
        CATransaction.commit()
    }

    func configure(color: NSColor, isActive: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        haloLayer.fillColor = color.withAlphaComponent(0.32).cgColor
        CATransaction.commit()

        if isActive && !installed {
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 0.82
            scale.toValue = 1.48
            scale.duration = 2.6
            scale.autoreverses = true
            scale.repeatCount = .greatestFiniteMagnitude
            scale.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            scale.isRemovedOnCompletion = false
            haloLayer.add(scale, forKey: "cn.pulse.scale")

            let opacity = CABasicAnimation(keyPath: "opacity")
            opacity.fromValue = 0.25
            opacity.toValue = 0.72
            opacity.duration = 2.6
            opacity.autoreverses = true
            opacity.repeatCount = .greatestFiniteMagnitude
            opacity.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            opacity.isRemovedOnCompletion = false
            haloLayer.add(opacity, forKey: "cn.pulse.opacity")
            installed = true
        }

        if isActive != currentlyActive {
            currentlyActive = isActive
            guard let root = layer else { return }
            if !isActive {
                let paused = root.convertTime(CACurrentMediaTime(), from: nil)
                root.speed = 0
                root.timeOffset = paused
                haloLayer.opacity = 0.0
            } else {
                let paused = root.timeOffset
                root.speed = 1
                root.timeOffset = 0
                root.beginTime = 0
                root.beginTime = root.convertTime(CACurrentMediaTime(), from: nil) - paused
                haloLayer.opacity = 0.55
            }
        }
    }
}

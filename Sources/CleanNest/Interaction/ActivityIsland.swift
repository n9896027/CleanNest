import CleanNestCore
import SwiftUI

/// Top-center morphing L2 glass Activity Island:
/// - Idle: `120 × 28` capsule with a single calm indicator dot.
/// - Scanning: morphs via `matchedGeometryEffect` + `CNMotion.morph` (`spring(0.5, bounce: 0.2)`) to `360 × 44`,
///   displaying a 3.5pt progress line with leading endpoint glow, tabular `numericText` count,
///   trailing 4-character Kinetic Scramble monospace path (`80ms/frame`),
///   and a 2.4s `AngularGradient` Border Beam (~12% bright arc).
/// - Completed: contracts into `"✓ 3.2 GB"` for 2s before returning to idle.
/// - Frozen halts Beam & Scramble cleanly retaining last frame; Reduce Motion cross-fades without morph.
struct ActivityIsland: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(LiveSurfaceGate.self) private var gate
    @Environment(SurfaceInteractionState.self) private var surfaceState

    var syntheticTime: Double? = nil

    @Namespace private var islandNamespace
    @State private var completionBanner: String?
    @State private var completionDismissTask: Task<Void, Never>?
    @State private var wasScanning = false

    private static let scrambleGlyphs = Array("0123456789ABCDEF")

    private enum DisplayMode: Equatable {
        case idle
        case scanning(progress: Double, examined: Int, path: String)
        case completed(String)

        enum ShellKind: Equatable {
            case idle
            case scanning
            case completed
        }

        var shellKind: ShellKind {
            switch self {
            case .idle: return .idle
            case .scanning: return .scanning
            case .completed: return .completed
            }
        }
    }

    private var displayMode: DisplayMode {
        if let override = surfaceState.islandOverride {
            switch override {
            case let .scanning(progress, count, path):
                return .scanning(progress: progress, examined: count, path: path)
            case let .completed(summary):
                return .completed(summary)
            }
        }
        if store.cleanupScanIsActive || store.phase.isBusy {
            let stage = store.cleanupStage
            let progress = stage?.fraction ?? 0.42
            let examined = stage?.examined ?? 0
            let path = store.phase.message ?? "~/Library/Caches/DerivedData"
            return .scanning(progress: progress, examined: examined, path: path)
        }
        if let completionBanner {
            return .completed(completionBanner)
        }
        return .idle
    }

    private var isReduced: Bool {
        (surfaceState.syntheticReduceMotion ?? reduceMotion) || gate.reduceMotionActive
    }

    private var accent: Color {
        switch visualSkin {
        case .classic: return CNSurfaceTokens.classicPrimaryAccent(for: colorScheme)
        case .cosmic: return CNSurfaceTokens.cosmicAmberGold
        case .aurora: return CNSurfaceTokens.accent(for: colorScheme)
        }
    }

    private var highlight: Color {
        visualSkin == .cosmic ? CNSurfaceTokens.cosmicChampagne : CNSurfaceTokens.scanHighlight(for: colorScheme)
    }

    var body: some View {
        let mode = displayMode
        let isScanning: Bool = {
            if case .scanning = mode { return true }
            return false
        }()

        ZStack {
            switch mode {
            case .idle:
                idlePill
            case let .scanning(progress, examined, path):
                scanningPill(progress: progress, examined: examined, path: path)
            case let .completed(summary):
                completedPill(summary: summary)
            }
        }
        .animation(
            isReduced ? .easeInOut(duration: 0.2) : CNMotion.resolved(CNMotion.morph, gate: gate),
            value: mode.shellKind
        )
        .onChange(of: store.cleanupScanIsActive) { _, active in
            if active {
                wasScanning = true
                completionDismissTask?.cancel()
                completionBanner = nil
            } else if wasScanning {
                wasScanning = false
                let bytes = store.cleanupPotentialBytes
                let label = bytes > 0 ? "✓ \(CleanNestFormatting.bytes(bytes))" : "✓ 扫描完成"
                showCompletionBriefly(label)
            }
        }
        .onDisappear {
            completionDismissTask?.cancel()
            completionDismissTask = nil
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isScanning ? CNL10n.string("正在扫描") : CNL10n.string("活动状态"))
    }

    private var idlePill: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(accent.opacity(colorScheme == .dark ? 0.72 : 0.80))
                .frame(width: 5.5, height: 5.5)
            Text("CLEANNEST")
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .tracking(1.4)
                .foregroundStyle(CNSurfaceTokens.microLabelColor(for: colorScheme))
        }
        .frame(width: 120, height: 28)
        .cnGlassCapsule(.l2Floating)
        .modifier(IslandMatchedGeometry(id: "cn.island.shell", namespace: islandNamespace, enabled: !isReduced))
    }

    private func completedPill(summary: String) -> some View {
        HStack(spacing: 6) {
            Text(summary)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(accent)
        }
        .padding(.horizontal, 16)
        .frame(minWidth: 136, minHeight: 32, maxHeight: 32)
        .cnGlassCapsule(.l2Floating)
        .overlay {
            Capsule()
                .strokeBorder(accent.opacity(0.45), lineWidth: 1)
        }
        .modifier(IslandMatchedGeometry(id: "cn.island.shell", namespace: islandNamespace, enabled: !isReduced))
    }

    private func scanningPill(progress: Double, examined: Int, path: String) -> some View {
        let clamped = min(1.0, max(0.05, progress))

        return Group {
            if let synthetic = syntheticTime ?? surfaceState.syntheticTime {
                scanningPillContent(progress: clamped, examined: examined, path: path, time: synthetic)
            } else {
                TimelineView(
                    .animation(
                        minimumInterval: gate.isLive ? 0.08 : 1.0,
                        paused: gate.mode == .frozen || isReduced
                    )
                ) { timeline in
                    let t = gate.isLive ? timeline.date.timeIntervalSinceReferenceDate : 0
                    scanningPillContent(progress: clamped, examined: examined, path: path, time: t)
                }
            }
        }
    }

    private func scanningPillContent(
        progress: Double,
        examined: Int,
        path: String,
        time: Double
    ) -> some View {
        let beamAngle = Angle.degrees((time / 2.4).truncatingRemainder(dividingBy: 1.0) * 360.0)
        let scrambleFrame = Int((time / 0.08).rounded(.down))
        let (lockedPrefix, scrambledSuffix) = splitScramblePath(path, frame: scrambleFrame)

        return VStack(spacing: 5) {
            HStack(spacing: 8) {
                Circle()
                    .fill(highlight)
                    .frame(width: 6, height: 6)
                    .shadow(color: accent.opacity(0.75), radius: 5)

                // Monospace path: crisp locked prefix + restrained trailing 4-char Kinetic Scramble in soft ice-cyan (α0.78).
                HStack(spacing: 0) {
                    Text(verbatim: lockedPrefix)
                        .foregroundStyle(CNSurfaceTokens.primaryInk(for: colorScheme))
                        .lineLimit(1)
                        .truncationMode(.head)
                    Text(verbatim: scrambledSuffix)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(
                            visualSkin == .cosmic
                                ? CNSurfaceTokens.cosmicAmberGold.opacity(0.84)
                                : (colorScheme == .dark
                                    ? Color(red: 0.620, green: 0.855, blue: 0.960).cosmicWarm(Color(red: 0.960, green: 0.779, blue: 0.620)).opacity(0.78)
                                    : accent.opacity(0.78))
                        )
                        .shadow(
                            color: accent.opacity(colorScheme == .dark ? 0.22 : 0.10),
                            radius: 2.0
                        )
                }
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .tracking(0.6)
                .frame(maxWidth: .infinity, alignment: .leading)

                Text("\(examined.formatted())")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(CNSurfaceTokens.primaryInk(for: colorScheme))
                    .transaction { $0.animation = nil }
            }

            // Thin 3.5pt scan progress bar with leading endpoint glow.
            GeometryReader { barGeo in
                let w = barGeo.size.width
                let fillW = max(8, w * progress)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(
                            colorScheme == .dark
                                ? Color.white.opacity(0.08)
                                : Color.black.opacity(0.07)
                        )
                        .frame(height: 3.5)

                    Capsule()
                        .fill(
                            visualSkin == .cosmic
                                ? LinearGradient(
                                    colors: [CNSurfaceTokens.cosmicCopperGlow, CNSurfaceTokens.cosmicAmberGold, CNSurfaceTokens.cosmicChampagne],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                                : CNSurfaceTokens.scanGradient(for: colorScheme)
                        )
                        .frame(width: fillW, height: 3.5)

                    // Leading tip glow
                    Circle()
                        .fill(colorScheme == .dark ? Color.white : highlight)
                        .frame(width: 5.5, height: 5.5)
                        .shadow(color: highlight.opacity(0.85), radius: 6)
                        .shadow(color: accent.opacity(0.60), radius: 10)
                        .offset(x: fillW - 3.5)
                }
            }
            .frame(height: 6)
        }
        .padding(.horizontal, 16)
        .frame(width: 360, height: 44)
        .cnGlassCapsule(.l2Floating)
        .cnLiquidGlassLens(isCapsule: true, intensity: 1.05)
        .background {
            // Soft quad-spectral Siri-Glow dispersion halo behind active scanning island (Aurora only)
            if visualSkin == .aurora && !isReduced {
                Capsule()
                    .fill(
                        AngularGradient(
                            stops: [
                                .init(color: CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(colorScheme == .dark ? 0.55 : 0.28), location: 0.00),
                                .init(color: CNSurfaceTokens.auroraIce(for: colorScheme).opacity(colorScheme == .dark ? 0.62 : 0.30), location: 0.28),
                                .init(color: CNSurfaceTokens.auroraIndigo(for: colorScheme).opacity(colorScheme == .dark ? 0.52 : 0.24), location: 0.52),
                                .init(color: CNSurfaceTokens.auroraAmber(for: colorScheme).opacity(colorScheme == .dark ? 0.56 : 0.26), location: 0.74),
                                .init(color: CNSurfaceTokens.auroraRose(for: colorScheme).opacity(colorScheme == .dark ? 0.44 : 0.22), location: 0.88),
                                .init(color: CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(colorScheme == .dark ? 0.55 : 0.28), location: 1.00)
                            ],
                            center: .center,
                            angle: beamAngle
                        )
                    )
                    .blur(radius: 14)
                    .opacity(gate.isLive || syntheticTime != nil ? 0.88 : 0.42)
                    .allowsHitTesting(false)
            }
        }
        .overlay {
            // High-saturation Quad-Spectral Siri-Glow Conic Beam (Aurora only; zero HSV purple crossover)
            if visualSkin == .aurora && (gate.isLive || syntheticTime != nil) && !isReduced {
                Capsule()
                    .strokeBorder(
                        AngularGradient(
                            stops: [
                                .init(color: CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(0.28), location: 0.00),
                                .init(color: CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(0.95), location: 0.14),
                                .init(color: CNSurfaceTokens.auroraIce(for: colorScheme).opacity(0.98), location: 0.30),
                                .init(color: colorScheme == .dark ? Color.white : CNSurfaceTokens.auroraIce(for: .light), location: 0.37),
                                .init(color: CNSurfaceTokens.auroraIndigo(for: colorScheme).opacity(0.92), location: 0.50),
                                .init(color: CNSurfaceTokens.auroraIce(for: colorScheme).opacity(0.76), location: 0.64),
                                .init(color: CNSurfaceTokens.auroraAmber(for: colorScheme).opacity(0.94), location: 0.78),
                                .init(color: CNSurfaceTokens.auroraRose(for: colorScheme).opacity(0.84), location: 0.89),
                                .init(color: CNSurfaceTokens.auroraEmerald(for: colorScheme).opacity(0.28), location: 1.00)
                            ],
                            center: .center,
                            angle: beamAngle
                        ),
                        lineWidth: 2.0
                    )
                    .allowsHitTesting(false)
            } else if visualSkin == .cosmic && (gate.isLive || syntheticTime != nil) && !isReduced {
                Capsule()
                    .strokeBorder(
                        AngularGradient(
                            stops: [
                                .init(color: CNSurfaceTokens.cosmicCopperGlow.opacity(0.28), location: 0.00),
                                .init(color: CNSurfaceTokens.cosmicAmberGold.opacity(0.88), location: 0.24),
                                .init(color: CNSurfaceTokens.cosmicChampagne.opacity(0.96), location: 0.36),
                                .init(color: CNSurfaceTokens.cosmicAmberGold.opacity(0.72), location: 0.56),
                                .init(color: CNSurfaceTokens.cosmicCopperGlow.opacity(0.28), location: 1.00)
                            ],
                            center: .center,
                            angle: beamAngle
                        ),
                        lineWidth: 1.35
                    )
                    .allowsHitTesting(false)
            } else {
                Capsule()
                    .strokeBorder(
                        (visualSkin == .cosmic ? CNSurfaceTokens.cosmicAmberGold : CNSurfaceTokens.auroraIce(for: colorScheme)).opacity(0.35),
                        lineWidth: 1
                    )
                    .allowsHitTesting(false)
            }
        }
        .modifier(IslandMatchedGeometry(id: "cn.island.shell", namespace: islandNamespace, enabled: !isReduced))
    }

    private func splitScramblePath(_ raw: String, frame: Int) -> (String, String) {
        let trimmed: String
        if raw.count > 24 {
            let comps = raw.split(separator: "/").map(String.init)
            if comps.count >= 2 {
                let tailTwo = comps.suffix(2).joined(separator: "/")
                trimmed = "…/" + (tailTwo.count > 22 ? String(tailTwo.suffix(22)) : tailTwo)
            } else {
                trimmed = "…/" + String(raw.suffix(20))
            }
        } else {
            trimmed = raw
        }
        guard trimmed.count > 4 else { return (trimmed, "") }
        let prefix = String(trimmed.dropLast(4))
        if !gate.isLive || isReduced {
            return (prefix, String(trimmed.suffix(4)))
        }
        let glyphs = Self.scrambleGlyphs
        var out = ""
        out.reserveCapacity(4)
        for idx in 0..<4 {
            let hash = abs((frame &* 31 &+ idx &* 17 &+ trimmed.count &* 7)) % glyphs.count
            out.append(glyphs[hash])
        }
        return (prefix, out)
    }

    private func showCompletionBriefly(_ label: String) {
        completionDismissTask?.cancel()
        completionBanner = label
        completionDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.0))
            guard !Task.isCancelled else { return }
            completionBanner = nil
        }
    }
}

private struct IslandMatchedGeometry: ViewModifier {
    let id: String
    let namespace: Namespace.ID
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.matchedGeometryEffect(id: id, in: namespace)
        } else {
            content
        }
    }
}

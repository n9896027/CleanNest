import Foundation
import SwiftUI

/// L0 Scene backdrop:
/// - Dark: `#07080C` base, upper-center radial lift `#11131A` (radius 60% width),
///   static 18pt dot matrix (`α0.025`), subtle corner vignette.
/// - Light: Warm porcelain matte `#F4F2ED`, radial lift `#FBFAF7`, warm gray 18pt dot matrix (`α0.035`), zero vignette.
/// - Live interactive response: subtly brightens dots within 200pt of cursor (disabled when frozen or Reduce Motion).
struct SceneBackdrop: View {
    @Environment(\.cnVisualSkin) private var visualSkin
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(LiveSurfaceGate.self) private var gate
    @Environment(SurfaceInteractionState.self) private var surfaceState

    var cursorPoint: CGPoint?

    private static let dotSpacing: CGFloat = 18
    private static let cursorRadius: CGFloat = 200

    private var effectiveCursor: CGPoint? {
        guard visualSkin == .aurora, gate.isLive, !reduceMotion, !gate.reduceMotionActive else { return nil }
        return surfaceState.syntheticCursorPoint ?? cursorPoint
    }

    var body: some View {
        if visualSkin == .classic {
            CNSurfaceTokens.classicCanvas(for: colorScheme)
                .ignoresSafeArea()
        } else {
            auroraBackdrop
        }
    }

    private var auroraBackdrop: some View {
        GeometryReader { geo in
            let size = geo.size
            let liftRadius = max(size.width * 0.60, 320)

            ZStack {
                CNSurfaceTokens.sceneBase(for: colorScheme)

                RadialGradient(
                    colors: [
                        CNSurfaceTokens.sceneRadialLift(for: colorScheme),
                        CNSurfaceTokens.sceneBase(for: colorScheme).opacity(0)
                    ],
                    center: UnitPoint(x: 0.5, y: 0.22),
                    startRadius: 10,
                    endRadius: liftRadius
                )

                // Cached static dot-matrix layer rendered via lightweight Canvas (zero per-frame redraws at rest).
                Canvas(opaque: false, rendersAsynchronously: false) { context, canvasSize in
                    let dotColor = CNSurfaceTokens.dotColor(for: colorScheme)
                    let cols = Int(canvasSize.width / Self.dotSpacing) + 1
                    let rows = Int(canvasSize.height / Self.dotSpacing) + 1
                    var basePath = Path()
                    for row in 0...rows {
                        let y = CGFloat(row) * Self.dotSpacing
                        for col in 0...cols {
                            let x = CGFloat(col) * Self.dotSpacing
                            basePath.addRect(CGRect(x: x, y: y, width: 1.25, height: 1.25))
                        }
                    }
                    context.fill(basePath, with: .color(dotColor))

                    // Cursor proximity dot lift (200pt falloff) only when live & cursor present.
                    if let pt = effectiveCursor {
                        let minCol = max(0, Int((pt.x - Self.cursorRadius) / Self.dotSpacing))
                        let maxCol = min(cols, Int((pt.x + Self.cursorRadius) / Self.dotSpacing) + 1)
                        let minRow = max(0, Int((pt.y - Self.cursorRadius) / Self.dotSpacing))
                        let maxRow = min(rows, Int((pt.y + Self.cursorRadius) / Self.dotSpacing) + 1)
                        let accent = CNSurfaceTokens.accent(for: colorScheme)
                        let maxBoost: Double = colorScheme == .dark ? 0.22 : 0.16

                        for row in minRow...maxRow {
                            let y = CGFloat(row) * Self.dotSpacing
                            let dy = y - pt.y
                            for col in minCol...maxCol {
                                let x = CGFloat(col) * Self.dotSpacing
                                let dx = x - pt.x
                                let dist = CGFloat(Foundation.hypot(Double(dx), Double(dy)))
                                guard dist < Self.cursorRadius else { continue }
                                let t = 1.0 - (dist / Self.cursorRadius)
                                let falloff = t * t
                                let rect = CGRect(x: x - 0.15, y: y - 0.15, width: 1.55, height: 1.55)
                                context.fill(
                                    Path(rect),
                                    with: .color(accent.opacity(maxBoost * falloff))
                                )
                            }
                        }
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)

                // Dark-mode corner vignette only (light porcelain stays open & airy).
                if colorScheme == .dark {
                    RadialGradient(
                        colors: [
                            Color.clear,
                            Color.black.opacity(0.42)
                        ],
                        center: .center,
                        startRadius: min(size.width, size.height) * 0.36,
                        endRadius: max(size.width, size.height) * 0.78
                    )
                    .allowsHitTesting(false)
                }
            }
        }
        .ignoresSafeArea()
    }
}

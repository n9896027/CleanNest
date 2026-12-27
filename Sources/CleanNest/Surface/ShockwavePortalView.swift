import Foundation
import SwiftUI

/// Quad-spectral optical wavefront crest, chromatic prism split halos, and ionized stardust sparks
/// rendered over the expanding radial `clipShape` boundary during the 0.65s Classic <-> Aurora morph.
struct ShockwaveWavefrontRing: View {
    let center: CGPoint
    let radius: CGFloat
    let progress: Double
    let isDark: Bool
    let toAurora: Bool

    var body: some View {
        let env = Foundation.sin(min(1.0, max(0.0, progress)) * Double.pi)
        let scheme: ColorScheme = isDark ? .dark : .light
        let ringDiameter = max(4, radius * 2)
        let emerald = CNSurfaceTokens.auroraEmerald(for: scheme)
        let ice = CNSurfaceTokens.auroraIce(for: scheme)
        let indigo = CNSurfaceTokens.auroraIndigo(for: scheme)
        let amber = CNSurfaceTokens.auroraAmber(for: scheme)
        let rose = CNSurfaceTokens.auroraRose(for: scheme)
        let whiteCrest = Color.white.opacity(0.96)

        let bloomStops: [Gradient.Stop] = [
            Gradient.Stop(color: emerald, location: 0.00),
            Gradient.Stop(color: ice, location: 0.24),
            Gradient.Stop(color: indigo, location: 0.46),
            Gradient.Stop(color: ice, location: 0.60),
            Gradient.Stop(color: amber, location: 0.78),
            Gradient.Stop(color: rose, location: 0.90),
            Gradient.Stop(color: emerald, location: 1.00)
        ]
        let crestStops: [Gradient.Stop] = [
            Gradient.Stop(color: whiteCrest, location: 0.00),
            Gradient.Stop(color: emerald, location: 0.22),
            Gradient.Stop(color: ice, location: 0.48),
            Gradient.Stop(color: whiteCrest, location: 0.66),
            Gradient.Stop(color: amber, location: 0.84),
            Gradient.Stop(color: whiteCrest, location: 1.00)
        ]
        let bloomGradient = AngularGradient(
            stops: bloomStops,
            center: .center,
            angle: .degrees(progress * 180.0)
        )
        let crestGradient = AngularGradient(
            stops: crestStops,
            center: .center,
            angle: .degrees(-progress * 140.0)
        )

        ZStack {
            // 1. Wide luminous optical refraction wake trailing behind the portal wavefront
            Circle()
                .stroke(bloomGradient, lineWidth: CGFloat(32.0 * env))
                .frame(width: ringDiameter, height: ringDiameter)
                .blur(radius: 18)
                .opacity((isDark ? 0.78 : 0.48) * env)
                .position(center)

            // 2. Chromatic prism split outer halo (Emerald-Cyan displaced +7pt)
            Circle()
                .stroke(emerald.opacity(isDark ? 0.78 : 0.55), lineWidth: CGFloat(3.4 * env))
                .frame(width: ringDiameter + 14, height: ringDiameter + 14)
                .blur(radius: 2.0)
                .opacity(env)
                .position(center)

            // 3. Chromatic prism split inner halo (Amber-Rose displaced -7pt)
            Circle()
                .stroke(amber.opacity(isDark ? 0.72 : 0.48), lineWidth: CGFloat(3.0 * env))
                .frame(width: max(4, ringDiameter - 14), height: max(4, ringDiameter - 14))
                .blur(radius: 2.0)
                .opacity(env)
                .position(center)

            // 4. Razor-sharp optical plasma wavefront crest
            let envFactor: Double = 0.45 + 0.55 * env
            let crestWidth: CGFloat = CGFloat(4.2 * envFactor)
            let crestOpacity: Double = (toAurora ? 0.98 : 0.82) * env
            Circle()
                .stroke(crestGradient, lineWidth: crestWidth)
                .frame(width: ringDiameter, height: ringDiameter)
                .shadow(color: ice.opacity(0.85), radius: 10)
                .opacity(crestOpacity)
                .position(center)

            // 5. 48 crisp ionized stardust sparks peeling off the expanding shockwave frontier
            Canvas(opaque: false, rendersAsynchronously: false) { context, _ in
                let palette: [Color] = [emerald, ice, indigo, amber, rose]
                for idx in 0..<48 {
                    let seed = Double(idx)
                    let angle = (seed / 48.0) * Double.pi * 2.0 + progress * 1.4
                    let radialJitter = (Foundation.sin(seed * 19.3) * 14.0)
                    let r = radius + CGFloat(radialJitter)
                    let px = center.x + CGFloat(Foundation.cos(angle)) * r
                    let py = center.y + CGFloat(Foundation.sin(angle)) * r
                    let trailR = r - CGFloat(10.0 + abs(Foundation.cos(seed * 7.1)) * 12.0)
                    let tx = center.x + CGFloat(Foundation.cos(angle)) * trailR
                    let ty = center.y + CGFloat(Foundation.sin(angle)) * trailR

                    let c = palette[idx % palette.count]
                    var streak = Path()
                    streak.move(to: CGPoint(x: tx, y: ty))
                    streak.addLine(to: CGPoint(x: px, y: py))
                    context.stroke(
                        streak,
                        with: .color(c.opacity(0.76 * env)),
                        style: StrokeStyle(lineWidth: 1.8, lineCap: .round)
                    )
                    let dotR: CGFloat = (idx % 3 == 0) ? 2.6 : 1.7
                    let dotRect = CGRect(x: px - dotR, y: py - dotR, width: dotR * 2, height: dotR * 2)
                    context.fill(Path(ellipseIn: dotRect), with: .color(whiteCrest.opacity(0.92 * env)))
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

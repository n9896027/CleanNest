import SwiftUI

/// CleanNest v0.20.0 optical glass surface system physics & motion curves.
/// Every animation passes through `CNMotion.resolved(_:gate:)` so frozen & Reduce Motion
/// states cleanly degrade without ad-hoc per-view checks.
enum CNMotion {
    static let snap = Animation.spring(duration: 0.25, bounce: 0.0)
    static let glide = Animation.spring(duration: 0.35, bounce: 0.0)
    static let jelly = Animation.spring(duration: 0.40, bounce: 0.30)
    static let liquid = Animation.spring(duration: 0.45, bounce: 0.25)
    static let morph = Animation.spring(duration: 0.50, bounce: 0.20)
    static let magnetic = Animation.spring(duration: 0.25, bounce: 0.20)
    static let spotlight = Animation.spring(duration: 0.30, bounce: 0.0)
    static let toastExpand = Animation.spring(duration: 0.40, bounce: 0.0)
    static let chartShift = Animation.spring(duration: 0.50, bounce: 0.0)

    @MainActor
    static func resolved(_ animation: Animation, gate: LiveSurfaceGate) -> Animation? {
        guard gate.mode != .frozen, !gate.reduceMotionActive else {
            return nil
        }
        return animation
    }

    @MainActor
    static func resolved(
        _ animation: Animation,
        gate: LiveSurfaceGate,
        reduceMotion: Bool
    ) -> Animation? {
        guard gate.mode != .frozen, !gate.reduceMotionActive, !reduceMotion else {
            return nil
        }
        return animation
    }
}

import CoreGraphics
import Foundation

/// Pure WindowServer -> AppKit screen coordinate conversion and occlusion coverage math
/// used by `DesktopWidgetHUD` to dim floating desktop cards only when covered by real windows.
public enum DesktopWidgetOcclusionGeometry {
    public static let minimumWindowDimension: CGFloat = 36
    public static let defaultMinimumCoverageRatio: CGFloat = 0.12
    public static let occludedPanelAlpha: CGFloat = 0.56
    public static let unoccludedPanelAlpha: CGFloat = 1.0

    /// Converts a CoreGraphics global window bounds rect (origin at top-left of primary screen)
    /// into AppKit global screen coordinates (origin at bottom-left of primary screen).
    /// Rejects non-finite rects and tiny helper/cursor/menu-bar rects (`< 36 pt`).
    public static func appKitRect(fromCGWindowRect cgRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect? {
        guard primaryScreenHeight.isFinite,
              primaryScreenHeight > 0,
              cgRect.origin.x.isFinite,
              cgRect.origin.y.isFinite,
              cgRect.width.isFinite,
              cgRect.height.isFinite,
              cgRect.width >= minimumWindowDimension,
              cgRect.height >= minimumWindowDimension else {
            return nil
        }
        let appKitY = primaryScreenHeight - cgRect.origin.y - cgRect.height
        guard appKitY.isFinite else { return nil }
        return CGRect(x: cgRect.origin.x, y: appKitY, width: cgRect.width, height: cgRect.height)
    }

    /// Converts a CoreGraphics `kCGWindowBounds` dictionary into AppKit global screen coordinates.
    public static func appKitRect(fromCGWindowBounds boundsDict: NSDictionary, primaryScreenHeight: CGFloat) -> CGRect? {
        var cgRect = CGRect.zero
        guard CGRectMakeWithDictionaryRepresentation(boundsDict as CFDictionary, &cgRect) else {
            return nil
        }
        return appKitRect(fromCGWindowRect: cgRect, primaryScreenHeight: primaryScreenHeight)
    }

    /// Computes a conservative coverage ratio `[0, 1]` of `cardRect` by `windowRects` using a
    /// deterministic grid when multiple windows overlap so overlapping windows cannot overcount > 100%.
    public static func coverageRatio(cardRect: CGRect, by windowRects: [CGRect]) -> CGFloat {
        let cardArea = cardRect.width * cardRect.height
        guard cardRect.width.isFinite,
              cardRect.height.isFinite,
              cardArea > 1 else {
            return 0
        }

        let clippedRects: [CGRect] = windowRects.compactMap { winRect in
            guard winRect.origin.x.isFinite,
                  winRect.origin.y.isFinite,
                  winRect.width.isFinite,
                  winRect.height.isFinite,
                  winRect.width > 0,
                  winRect.height > 0 else {
                return nil
            }
            let inter = cardRect.intersection(winRect)
            guard !inter.isNull, inter.width > 0, inter.height > 0 else {
                return nil
            }
            return inter
        }

        if clippedRects.isEmpty {
            return 0
        }
        if clippedRects.count == 1 {
            let singleArea = clippedRects[0].width * clippedRects[0].height
            return min(1, max(0, singleArea / cardArea))
        }

        // Exact disjoint slab decomposition along X and Y boundaries of clippedRects.
        var xs: [CGFloat] = [cardRect.minX, cardRect.maxX]
        var ys: [CGFloat] = [cardRect.minY, cardRect.maxY]
        xs.reserveCapacity(clippedRects.count * 2 + 2)
        ys.reserveCapacity(clippedRects.count * 2 + 2)
        for r in clippedRects {
            xs.append(r.minX)
            xs.append(r.maxX)
            ys.append(r.minY)
            ys.append(r.maxY)
        }
        xs.sort()
        ys.sort()

        var unionArea: CGFloat = 0
        for ix in 0..<(xs.count - 1) {
            let dx = xs[ix + 1] - xs[ix]
            guard dx > 0.001 else { continue }
            let midX = (xs[ix] + xs[ix + 1]) * 0.5
            for iy in 0..<(ys.count - 1) {
                let dy = ys[iy + 1] - ys[iy]
                guard dy > 0.001 else { continue }
                let midPoint = CGPoint(x: midX, y: (ys[iy] + ys[iy + 1]) * 0.5)
                if clippedRects.contains(where: { $0.contains(midPoint) }) {
                    unionArea += dx * dy
                }
            }
        }
        return min(1, max(0, unionArea / cardArea))
    }

    /// Returns true when at least `minimumCoverageRatio` of `cardRect` is covered by the union of `windowRects`.
    public static func isCardOccluded(
        cardRect: CGRect,
        by windowRects: [CGRect],
        minimumCoverageRatio: CGFloat = defaultMinimumCoverageRatio
    ) -> Bool {
        guard minimumCoverageRatio.isFinite else { return false }
        let threshold = max(0.01, min(1.0, minimumCoverageRatio))
        return coverageRatio(cardRect: cardRect, by: windowRects) >= threshold
    }
}

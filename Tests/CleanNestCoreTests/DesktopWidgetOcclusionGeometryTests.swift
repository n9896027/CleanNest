import CoreGraphics
import Foundation
import XCTest
@testable import CleanNestCore

final class DesktopWidgetOcclusionGeometryTests: XCTestCase {
    func testAppKitRectFlipsYOriginCorrectly() throws {
        // Primary screen 1440x900: CG window at top-left (x=100, y=50, w=300, h=200)
        // -> AppKit y = 900 - 50 - 200 = 650
        let cg = CGRect(x: 100, y: 50, width: 300, height: 200)
        let converted = try XCTUnwrap(
            DesktopWidgetOcclusionGeometry.appKitRect(fromCGWindowRect: cg, primaryScreenHeight: 900)
        )
        XCTAssertEqual(converted, CGRect(x: 100, y: 650, width: 300, height: 200))
    }

    func testAppKitRectHandlesSecondaryDisplayNegativeAndExtendedCoordinates() throws {
        // Window above primary screen in CG space (y = -400, h = 300) on 1080p primary -> AppKit y = 1080 - (-400) - 300 = 1180
        let cgAbove = CGRect(x: -1920, y: -400, width: 800, height: 300)
        let converted = try XCTUnwrap(
            DesktopWidgetOcclusionGeometry.appKitRect(fromCGWindowRect: cgAbove, primaryScreenHeight: 1080)
        )
        XCTAssertEqual(converted, CGRect(x: -1920, y: 1180, width: 800, height: 300))
    }

    func testAppKitRectRejectsTinyMenuBarAndCursorHelperWindows() {
        // Menu bar strip height 24 < 36 -> nil
        XCTAssertNil(
            DesktopWidgetOcclusionGeometry.appKitRect(
                fromCGWindowRect: CGRect(x: 0, y: 0, width: 1440, height: 24),
                primaryScreenHeight: 900
            )
        )
        // Cursor / status helper width 20 < 36 -> nil
        XCTAssertNil(
            DesktopWidgetOcclusionGeometry.appKitRect(
                fromCGWindowRect: CGRect(x: 400, y: 100, width: 20, height: 120),
                primaryScreenHeight: 900
            )
        )
    }

    func testAppKitRectRejectsNonFiniteAndInvalidScreenDimensions() {
        let valid = CGRect(x: 40, y: 40, width: 200, height: 200)
        XCTAssertNil(DesktopWidgetOcclusionGeometry.appKitRect(fromCGWindowRect: valid, primaryScreenHeight: 0))
        XCTAssertNil(DesktopWidgetOcclusionGeometry.appKitRect(fromCGWindowRect: valid, primaryScreenHeight: -900))
        XCTAssertNil(DesktopWidgetOcclusionGeometry.appKitRect(fromCGWindowRect: valid, primaryScreenHeight: .nan))
        XCTAssertNil(
            DesktopWidgetOcclusionGeometry.appKitRect(
                fromCGWindowRect: CGRect(x: CGFloat.infinity, y: 10, width: 200, height: 200),
                primaryScreenHeight: 900
            )
        )
    }

    func testAppKitRectFromCGWindowBoundsDictionary() throws {
        let cg = CGRect(x: 240, y: 120, width: 500, height: 360)
        let dict = try XCTUnwrap(cg.dictionaryRepresentation as NSDictionary?)
        let converted = try XCTUnwrap(
            DesktopWidgetOcclusionGeometry.appKitRect(fromCGWindowBounds: dict, primaryScreenHeight: 1000)
        )
        XCTAssertEqual(converted, CGRect(x: 240, y: 520, width: 500, height: 360))
        XCTAssertNil(DesktopWidgetOcclusionGeometry.appKitRect(fromCGWindowBounds: NSDictionary(), primaryScreenHeight: 1000))
    }

    func testCoverageRatioZeroWhenDisjointOrTouchingEdgeOnly() {
        let card = CGRect(x: 100, y: 100, width: 200, height: 100)
        let disjoint = CGRect(x: 400, y: 400, width: 300, height: 300)
        let touchingRightEdge = CGRect(x: 300, y: 100, width: 200, height: 100)
        XCTAssertEqual(DesktopWidgetOcclusionGeometry.coverageRatio(cardRect: card, by: [disjoint, touchingRightEdge]), 0)
        XCTAssertFalse(DesktopWidgetOcclusionGeometry.isCardOccluded(cardRect: card, by: [disjoint, touchingRightEdge]))
    }

    func testSingleWindowOcclusionThresholdBoundaryAtTwelvePercent() {
        // Card 100x100 = 10,000 sq pt. Default threshold = 0.12 (1,200 sq pt).
        let card = CGRect(x: 0, y: 0, width: 100, height: 100)
        let elevenPercent = CGRect(x: 0, y: 0, width: 11, height: 100)
        let twelvePercent = CGRect(x: 0, y: 0, width: 12, height: 100)

        XCTAssertEqual(DesktopWidgetOcclusionGeometry.coverageRatio(cardRect: card, by: [elevenPercent]), 0.11, accuracy: 0.0001)
        XCTAssertFalse(DesktopWidgetOcclusionGeometry.isCardOccluded(cardRect: card, by: [elevenPercent]))

        XCTAssertEqual(DesktopWidgetOcclusionGeometry.coverageRatio(cardRect: card, by: [twelvePercent]), 0.12, accuracy: 0.0001)
        XCTAssertTrue(DesktopWidgetOcclusionGeometry.isCardOccluded(cardRect: card, by: [twelvePercent]))
        XCTAssertEqual(DesktopWidgetOcclusionGeometry.occludedPanelAlpha, 0.56, accuracy: 0.0001)
    }

    func testOverlappingWindowsUseExactUnionAndNeverDoubleCount() {
        // Two stacked windows covering the EXACT SAME 8% strip of the card MUST stay at 8% (< 12%), NOT sum to 16%!
        let card = CGRect(x: 0, y: 0, width: 100, height: 100)
        let windowA = CGRect(x: -50, y: 0, width: 58, height: 100) // overlaps x in [0, 8] -> 8%
        let windowB = CGRect(x: -20, y: 0, width: 28, height: 100) // overlaps x in [0, 8] -> 8%
        let windowC = CGRect(x: 0, y: 0, width: 8, height: 50)     // subset -> 4%

        let ratio = DesktopWidgetOcclusionGeometry.coverageRatio(cardRect: card, by: [windowA, windowB, windowC])
        XCTAssertEqual(ratio, 0.08, accuracy: 0.0001)
        XCTAssertFalse(DesktopWidgetOcclusionGeometry.isCardOccluded(cardRect: card, by: [windowA, windowB, windowC]))
    }

    func testDisjointSmallWindowsAccumulateCoverageAcrossThreshold() {
        // Two disjoint 7% windows -> 14% union >= 12% -> occluded!
        let card = CGRect(x: 0, y: 0, width: 100, height: 100)
        let leftSevenPercent = CGRect(x: 0, y: 0, width: 7, height: 100)
        let rightSevenPercent = CGRect(x: 93, y: 0, width: 7, height: 100)

        let ratio = DesktopWidgetOcclusionGeometry.coverageRatio(cardRect: card, by: [leftSevenPercent, rightSevenPercent])
        XCTAssertEqual(ratio, 0.14, accuracy: 0.0001)
        XCTAssertTrue(DesktopWidgetOcclusionGeometry.isCardOccluded(cardRect: card, by: [leftSevenPercent, rightSevenPercent]))
    }

    func testCoverageRatioClampedAtOneAndRejectsDegenerateCards() {
        let card = CGRect(x: 50, y: 50, width: 200, height: 120)
        let fullscreenA = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let fullscreenB = CGRect(x: 0, y: 0, width: 1440, height: 900)
        XCTAssertEqual(DesktopWidgetOcclusionGeometry.coverageRatio(cardRect: card, by: [fullscreenA, fullscreenB]), 1.0, accuracy: 0.0001)

        let zeroCard = CGRect(x: 50, y: 50, width: 0, height: 120)
        XCTAssertEqual(DesktopWidgetOcclusionGeometry.coverageRatio(cardRect: zeroCard, by: [fullscreenA]), 0)
        XCTAssertFalse(DesktopWidgetOcclusionGeometry.isCardOccluded(cardRect: card, by: [fullscreenA], minimumCoverageRatio: .nan))
    }
}

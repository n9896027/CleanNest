import AppKit
import SwiftUI
import XCTest
@testable import CleanNest
@testable import CleanNestCore

final class ProFloatingCapsuleDragTests: XCTestCase {
    private let panelSize = NSSize(width: 520, height: ProFloatingCapsuleSizingPolicy.minimumPanelHeight)
    private let primaryScreen = NSRect(x: 0, y: 0, width: 1440, height: 900)
    private let secondaryScreen = NSRect(x: 1440, y: 0, width: 1920, height: 1080)

    func testSubThresholdMovementRemainsClickAndDoesNotDrag() {
        var machine = ProFloatingCapsuleDragStateMachine(threshold: 3.5, shadowOutset: ProFloatingHUDController.shadowOutset)
        let origin = NSPoint(x: 400, y: 760)
        machine.begin(screenPoint: NSPoint(x: 520, y: 790), windowOrigin: origin)

        // Small jitter (< 3.5pt) must pass through as a click so buttons remain crisp.
        let step1 = machine.update(
            screenPoint: NSPoint(x: 522.0, y: 791.5),
            panelSize: panelSize,
            visibleFrames: [primaryScreen]
        )
        XCTAssertEqual(step1, .pendingClick)
        XCTAssertFalse(machine.isDragging)
        XCTAssertEqual(machine.end(), .didClick)
    }

    func testMovementBeyondThresholdTransitionsToDragAndSuppressesClickOnRelease() {
        var machine = ProFloatingCapsuleDragStateMachine(threshold: 3.5, shadowOutset: ProFloatingHUDController.shadowOutset)
        let origin = NSPoint(x: 400, y: 760)
        machine.begin(screenPoint: NSPoint(x: 520, y: 790), windowOrigin: origin)

        let step = machine.update(
            screenPoint: NSPoint(x: 610, y: 710),
            panelSize: panelSize,
            visibleFrames: [primaryScreen]
        )
        guard case .dragging(let nextOrigin) = step else {
            XCTFail("Expected dragging step once cursor moves beyond 3.5pt threshold")
            return
        }
        XCTAssertTrue(machine.isDragging)
        XCTAssertEqual(nextOrigin.x, 490, accuracy: 0.5)
        XCTAssertEqual(nextOrigin.y, 680, accuracy: 0.5)
        XCTAssertEqual(machine.end(), .didDrag)
        XCTAssertFalse(machine.isDragging)
    }

    func testMultiDisplayDragClampsSafelyWithinDestinationScreenVisibleFrame() {
        let screens = [primaryScreen, secondaryScreen]
        var machine = ProFloatingCapsuleDragStateMachine(threshold: 3.5, shadowOutset: ProFloatingHUDController.shadowOutset)
        let startOrigin = NSPoint(x: 500, y: 700)
        machine.begin(screenPoint: NSPoint(x: 620, y: 730), windowOrigin: startOrigin)

        // Drag far past the top-right edge of the secondary display -> clamped inside secondary visibleFrame.
        let farStep = machine.update(
            screenPoint: NSPoint(x: 4000, y: 1500),
            panelSize: panelSize,
            visibleFrames: screens
        )
        guard case .dragging(let clamped) = farStep else {
            XCTFail("Expected clamped dragging origin on secondary display")
            return
        }
        let outset = ProFloatingHUDController.shadowOutset
        let maxExpectedX = secondaryScreen.maxX - panelSize.width - 8 + outset
        let maxExpectedY = secondaryScreen.maxY - panelSize.height - 8 + outset
        XCTAssertEqual(clamped.x, maxExpectedX, accuracy: 0.5)
        XCTAssertEqual(clamped.y, maxExpectedY, accuracy: 0.5)

        // Drag far off the bottom-left of primary screen -> clamped inside primary visibleFrame.
        let minStep = machine.update(
            screenPoint: NSPoint(x: -900, y: -500),
            panelSize: panelSize,
            visibleFrames: screens
        )
        guard case .dragging(let minClamped) = minStep else {
            XCTFail("Expected clamped dragging origin on primary display")
            return
        }
        XCTAssertEqual(minClamped.x, primaryScreen.minX + 8 - outset, accuracy: 0.5)
        XCTAssertEqual(minClamped.y, primaryScreen.minY + 8 - outset, accuracy: 0.5)
    }

    func testOriginStorePersistsAndRestoresAcrossDisplaysWithInMemoryDefaults() {
        let defaults = InMemoryTestDefaults()
        let store = ProFloatingCapsuleOriginStore(defaults: defaults)
        let screens = [primaryScreen, secondaryScreen]

        // Default initial position centers near the top of primary visibleFrame.
        let initial = store.resolvedInitialOrigin(
            for: panelSize,
            visibleFrames: screens,
            primaryVisibleFrame: primaryScreen
        )
        XCTAssertEqual(initial.x, primaryScreen.midX - panelSize.width / 2, accuracy: 0.5)
        XCTAssertEqual(initial.y, primaryScreen.maxY - panelSize.height - 16, accuracy: 0.5)

        // Save position on secondary display and restore it cleanly.
        let savedPoint = NSPoint(x: 1860, y: 640)
        store.save(savedPoint)
        let restored = store.resolvedInitialOrigin(
            for: panelSize,
            visibleFrames: screens,
            primaryVisibleFrame: primaryScreen
        )
        XCTAssertEqual(restored.x, savedPoint.x, accuracy: 0.5)
        XCTAssertEqual(restored.y, savedPoint.y, accuracy: 0.5)

        // When secondary display is unplugged, fall back gracefully to primary display.
        let fallback = store.resolvedInitialOrigin(
            for: panelSize,
            visibleFrames: [primaryScreen],
            primaryVisibleFrame: primaryScreen
        )
        XCTAssertTrue(primaryScreen.contains(NSPoint(x: fallback.x + panelSize.width / 2, y: fallback.y + panelSize.height / 2)))
    }

    @MainActor
    func testNonActivatingPanelSyntheticDragUpdatesFrameAndPersistsOrigin() {
        let defaults = InMemoryTestDefaults()
        let originStore = ProFloatingCapsuleOriginStore(defaults: defaults)
        let initialOrigin = NSPoint(x: 240, y: 620)
        let panel = ProFloatingCapsulePanel(
            contentRect: NSRect(origin: initialOrigin, size: panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)

        var committedOrigin: NSPoint?
        panel.onOriginCommitted = { origin in
            committedOrigin = origin
            originStore.save(origin)
        }

        let result = panel.handleSyntheticDragSequence(
            startScreenPoint: NSPoint(x: 340, y: 650),
            dragScreenPoints: [
                NSPoint(x: 341, y: 650.5),   // below threshold
                NSPoint(x: 420, y: 580),     // crosses threshold
                NSPoint(x: 560, y: 510)      // final drag position
            ],
            visibleFrames: [primaryScreen, secondaryScreen]
        )

        XCTAssertTrue(result.didDrag)
        XCTAssertEqual(result.finalOrigin.x, 460, accuracy: 0.5)
        XCTAssertEqual(result.finalOrigin.y, 480, accuracy: 0.5)
        XCTAssertEqual(panel.frame.origin.x, 460, accuracy: 0.5)
        XCTAssertEqual(panel.frame.origin.y, 480, accuracy: 0.5)
        XCTAssertEqual(committedOrigin?.x ?? -1, 460, accuracy: 0.5)
        XCTAssertEqual(committedOrigin?.y ?? -1, 480, accuracy: 0.5)
        XCTAssertEqual(originStore.loadRawOrigin()?.x ?? -1, 460, accuracy: 0.5)
        XCTAssertEqual(originStore.loadRawOrigin()?.y ?? -1, 480, accuracy: 0.5)
    }

    // MARK: - Dynamic Adaptive Sizing, Anti-Jitter Stabilization & Post-Resize Clamping

    @MainActor
    func testDynamicAdaptiveWidthExpandsBeyondLegacy456ForLongZhAndEnReadouts() {
        let store = AppStore(
            settings: InMemoryTestDefaults(),
            demoModeOverride: true,
            startBackgroundTasks: false
        )
        defer { store.shutdownForTermination() }

        let longZhReadout = CapsuleReadout(
            mode: .escort,
            alarmTime: nil,
            standby: false,
            watts: "138.4 W",
            secondary: "400.0 GB/s",
            label: "理论峰值带宽",
            count: 12
        )
        let zhHosting = ProFloatingCapsuleHostingView(
            rootView: ProFloatingCapsulePreviewHost(
                store: store,
                outerPadding: ProFloatingHUDController.shadowOutset,
                overrideSnapshot: longZhReadout
            )
        )
        zhHosting.sizingOptions = [.intrinsicContentSize]
        let zhFitting = ProFloatingCapsuleSizingPolicy.measureFittingSize(of: zhHosting)
        let zhPanelSize = ProFloatingCapsuleSizingPolicy.stabilizedSize(currentSize: nil, fittingSize: zhFitting)

        // Must expand with full zero-truncation room and generous shadowOutset >= 20pt on all sides.
        XCTAssertGreaterThanOrEqual(ProFloatingHUDController.shadowOutset, 20)
        XCTAssertGreaterThan(zhFitting.width, 360)
        XCTAssertGreaterThanOrEqual(zhPanelSize.width, zhFitting.width + ProFloatingCapsuleSizingPolicy.horizontalSafetyAllowance)
        XCTAssertEqual(Int(zhPanelSize.width) % Int(ProFloatingCapsuleSizingPolicy.widthQuantum), 0)

        let longEnReadout = CapsuleReadout(
            mode: .critical,
            alarmTime: Date(timeIntervalSince1970: 1_700_000_000),
            standby: false,
            watts: "138.4 W",
            secondary: "400.0 GB/s",
            label: "Theoretical Peak Bandwidth",
            count: 12
        )
        let enHosting = ProFloatingCapsuleHostingView(
            rootView: ProFloatingCapsulePreviewHost(
                store: store,
                outerPadding: ProFloatingHUDController.shadowOutset,
                overrideSnapshot: longEnReadout
            )
        )
        enHosting.sizingOptions = [.intrinsicContentSize]
        let enFitting = ProFloatingCapsuleSizingPolicy.measureFittingSize(of: enHosting)
        let enPanelSize = ProFloatingCapsuleSizingPolicy.stabilizedSize(currentSize: nil, fittingSize: enFitting)

        XCTAssertGreaterThan(enFitting.width, 456)
        XCTAssertGreaterThan(enPanelSize.width, 456)
        XCTAssertGreaterThan(enPanelSize.width, zhPanelSize.width)
        XCTAssertGreaterThanOrEqual(enPanelSize.width, enFitting.width + ProFloatingCapsuleSizingPolicy.horizontalSafetyAllowance)
        XCTAssertEqual(Int(enPanelSize.width) % Int(ProFloatingCapsuleSizingPolicy.widthQuantum), 0)
    }

    func testWidthStabilizationPreventsTickJitterAndShrinksOnlyOnLargeDrop() {
        // Initial measurement: 500pt fitting -> +8 safety = 508 -> quantized to 512pt.
        let initial = ProFloatingCapsuleSizingPolicy.stabilizedSize(
            currentSize: nil,
            fittingSize: NSSize(width: 500, height: 94)
        )
        XCTAssertEqual(initial.width, 512)

        // Small numeric drop (e.g. "138.4 W" -> "38.4 W", ~10pt narrower) must NOT shrink or jitter.
        let afterSmallDrop = ProFloatingCapsuleSizingPolicy.stabilizedSize(
            currentSize: initial,
            fittingSize: NSSize(width: 490, height: 94)
        )
        XCTAssertEqual(afterSmallDrop.width, 512)

        // Small numeric growth beyond current width MUST grow immediately (zero ellipsis).
        let afterGrowth = ProFloatingCapsuleSizingPolicy.stabilizedSize(
            currentSize: afterSmallDrop,
            fittingSize: NSSize(width: 530, height: 94)
        )
        XCTAssertEqual(afterGrowth.width, 544)

        // Moderate drop (<= 16pt) stays stable at 544pt.
        let afterModerateDrop = ProFloatingCapsuleSizingPolicy.stabilizedSize(
            currentSize: afterGrowth,
            fittingSize: NSSize(width: 518, height: 94)
        )
        XCTAssertEqual(afterModerateDrop.width, 544)

        // Significant drop (> 16pt, e.g. switching from English/alarm to compact zh) shrinks cleanly.
        let afterLargeDrop = ProFloatingCapsuleSizingPolicy.stabilizedSize(
            currentSize: afterModerateDrop,
            fittingSize: NSSize(width: 470, height: 94)
        )
        XCTAssertEqual(afterLargeDrop.width, 480)
    }

    @MainActor
    func testAdaptiveWidthExpansionAndSubsequentDragStayClampedOnMultiDisplay() {
        let screens = [primaryScreen, secondaryScreen]
        let outset = ProFloatingHUDController.shadowOutset

        // Start near the right edge of primaryScreen with a 480pt panel, then adaptively expand to 616pt.
        let initialFrame = NSRect(x: 960, y: 760, width: 480, height: 94)
        let expandedSize = NSSize(width: 616, height: 94)
        let resized = ProFloatingCapsuleSizingPolicy.resizedFrame(
            currentFrame: initialFrame,
            targetSize: expandedSize,
            visibleFrames: screens,
            shadowOutset: outset
        )

        XCTAssertEqual(resized.size, expandedSize)
        XCTAssertLessThanOrEqual(resized.maxX, primaryScreen.maxX - 8 + outset + 0.5)
        XCTAssertGreaterThanOrEqual(resized.minX, primaryScreen.minX + 8 - outset - 0.5)

        // Now drag the dynamically widened real panel across onto secondaryScreen and verify clamping.
        let panel = ProFloatingCapsulePanel(
            contentRect: resized,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        let dragResult = panel.handleSyntheticDragSequence(
            startScreenPoint: NSPoint(x: resized.midX, y: resized.midY),
            dragScreenPoints: [
                NSPoint(x: 2400, y: 780),
                NSPoint(x: 4200, y: 1600)
            ],
            visibleFrames: screens
        )
        XCTAssertTrue(dragResult.didDrag)
        let expectedMaxX = secondaryScreen.maxX - expandedSize.width - 8 + outset
        let expectedMaxY = secondaryScreen.maxY - expandedSize.height - 8 + outset
        XCTAssertEqual(panel.frame.origin.x, expectedMaxX, accuracy: 0.5)
        XCTAssertEqual(panel.frame.origin.y, expectedMaxY, accuracy: 0.5)
        XCTAssertEqual(panel.frame.size, expandedSize)
    }
}

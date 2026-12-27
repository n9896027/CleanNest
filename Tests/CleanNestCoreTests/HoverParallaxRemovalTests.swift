import AppKit
import CleanNestCore
import Foundation
import SwiftUI
import XCTest
import simd
@testable import CleanNest

final class HoverParallaxRemovalTests: XCTestCase {
    private static let pointerSweepNormalized: [CGPoint?] = [
        nil,
        CGPoint(x: 0.0, y: 0.0),
        CGPoint(x: 0.25, y: 0.75),
        CGPoint(x: 0.5, y: 0.5),
        CGPoint(x: 0.75, y: 0.25),
        CGPoint(x: 1.0, y: 1.0)
    ]

    func testBackdropCursorParallaxStaysStrictlyZeroAcrossFullWindowSweep() {
        let viewport = CGSize(width: 1440, height: 900)
        let baseTransform = CosmicPlateCatalog.focalAspectFillTransform(viewportSize: viewport)
        XCTAssertEqual(baseTransform.scale.x, 1.0, accuracy: 1e-6)
        XCTAssertEqual(baseTransform.scale.y, 1.0, accuracy: 1e-6)
        XCTAssertEqual(baseTransform.offset.x, 0.0, accuracy: 1e-6)
        XCTAssertEqual(baseTransform.offset.y, 0.0, accuracy: 1e-6)

        for point in Self.pointerSweepNormalized {
            for paused in [false, true] {
                let offset = CosmicAerialCoordinator.resolvedCursorParallax(
                    cursorNormalized: point,
                    isPaused: paused
                )
                XCTAssertEqual(offset.x, 0.0, accuracy: 0.0, "Backdrop horizontal parallax must stay 0 for \(String(describing: point))")
                XCTAssertEqual(offset.y, 0.0, accuracy: 0.0, "Backdrop vertical parallax must stay 0 for \(String(describing: point))")
            }
        }
    }

    func testShaderSourceDoesNotApplyCursorParallaxOffsetToSampleUV() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let shaderURL = repoRoot.appendingPathComponent("Sources/CleanNest/Shaders/CNShaders.metal")
        let source = try String(contentsOf: shaderURL, encoding: .utf8)
        XCTAssertFalse(
            source.contains("+ U.parallaxRipple.xy"),
            "CNShaders.metal must never add cursor parallax offset to plate sampleUV"
        )
        XCTAssertTrue(
            source.contains("float2 sampleUV = viewUV * U.uvTransform.xy + U.uvTransform.zw;"),
            "CNShaders.metal must sample plate UV purely from static focal aspect-fill transform"
        )
        XCTAssertTrue(
            source.contains("aerial::interactionStardust(viewUV, focus, aspect, U.colorParams.z, dustStrength) * umbraMask;"),
            "CNShaders.metal must mask interaction stardust with umbraMask across the event horizon"
        )
    }

    func testNavigationAndCardHoverProduceZeroOffsetAndZeroTilt() {
        let cardSize = CGSize(width: 360, height: 200)
        let navItemSize = CGSize(width: 96, height: 38)

        for norm in Self.pointerSweepNormalized {
            let cardPoint = norm.map { CGPoint(x: $0.x * cardSize.width, y: $0.y * cardSize.height) }
            let navPoint = norm.map { CGPoint(x: $0.x * navItemSize.width, y: $0.y * navItemSize.height) }

            let cardOffset = SpotlightBorderModifier.hoverGeometryOffset(for: cardPoint, in: cardSize)
            XCTAssertEqual(cardOffset.width, 0.0, accuracy: 0.0)
            XCTAssertEqual(cardOffset.height, 0.0, accuracy: 0.0)

            let tilt = SpotlightBorderModifier.hoverTiltDegrees(for: cardPoint, in: cardSize)
            XCTAssertEqual(tilt.x, 0.0, accuracy: 0.0)
            XCTAssertEqual(tilt.y, 0.0, accuracy: 0.0)

            let navOffset = FloatingPillNav.magneticHoverOffset(localPoint: navPoint, itemSize: navItemSize)
            XCTAssertEqual(navOffset.width, 0.0, accuracy: 0.0)
            XCTAssertEqual(navOffset.height, 0.0, accuracy: 0.0)
        }
    }

    @MainActor
    func testStaticHoverStateToggleAcrossSkinsRemainsStable() {
        let store = AppStore(settings: EphemeralSnapshotDefaults(), demoModeOverride: true, startBackgroundTasks: false)
        defer { store.shutdownForTermination() }

        let windowSize = CGSize(width: 900, height: 520)
        for skin in CNVisualSkin.allCases {
            let gate = LiveSurfaceGate()
            gate.setClassicSkinStatic(skin == .classic)
            let surfaceState = SurfaceInteractionState()
            let view = VStack(spacing: 16) {
                Text("Telemetry")
                    .padding(16)
                    .frame(width: 320, height: 120)
                    .cnSpotlightBorder(cornerRadius: CNSurfaceTokens.cardRadius)
                FloatingPillNav(activeWorkspace: .home, onSelect: { _ in })
            }
            .frame(width: windowSize.width, height: windowSize.height)
            .coordinateSpace(name: "cn.window")
            .environmentObject(store)
            .environment(\.cnVisualSkin, skin)
            .environment(gate)
            .environment(surfaceState)

            let host = NSHostingView(rootView: view)
            host.frame = CGRect(origin: .zero, size: windowSize)
            for norm in Self.pointerSweepNormalized {
                surfaceState.syntheticCursorPoint = norm.map {
                    CGPoint(x: $0.x * windowSize.width, y: $0.y * windowSize.height)
                }
                host.layoutSubtreeIfNeeded()
                XCTAssertEqual(host.frame.size, windowSize)
            }
        }
    }
}

import XCTest
@testable import CleanNestCore

final class ThermalDetailSamplingGateTests: XCTestCase {
    func testPopoverAloneKeepsClusterSamplingEnabled() {
        XCTAssertTrue(ThermalDetailSamplingGate.enabled(
            mainWindowVisible: false,
            menuBarPopoverVisible: true
        ))
    }

    func testSleepClearsPopoverDrivenSamplingWhenTheMainWindowIsHidden() {
        XCTAssertFalse(ThermalDetailSamplingGate.enabled(
            mainWindowVisible: false,
            menuBarPopoverVisible: false
        ))
    }

    func testVisibleMainWindowKeepsSamplingAfterThePopoverCloses() {
        XCTAssertTrue(ThermalDetailSamplingGate.enabled(
            mainWindowVisible: true,
            menuBarPopoverVisible: false
        ))
    }

    func testSystemWillSleepClosesThePopoverThroughTheSamplingEntry() throws {
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: projectRoot.appendingPathComponent("Sources/CleanNest/AppStore+Lifecycle.swift"),
            encoding: .utf8
        )
        let marker = "func systemWillSleep()"
        let start = try XCTUnwrap(source.range(of: marker))
        let tail = source[start.upperBound...]
        let nextFunction = tail.range(of: "\n    func ")
        let body = String(nextFunction.map { tail[..<$0.lowerBound] } ?? tail)
        XCTAssertTrue(body.contains("setMenuBarPopoverVisible(false)"))
        XCTAssertFalse(body.contains("isMenuBarPopoverVisible = false"))
    }
}

import XCTest
@testable import CleanNestCore

final class ThermalAutopilotTests: XCTestCase {
    func testMissingAndOutOfRangeTemperatureHandsBackWithinOneSample() {
        let begin = Date(timeIntervalSince1970: 10)
        for missing: Double? in [nil, .nan, -1, 121] {
            var engine = ThermalAutopilotEngine()
            _ = engine.advance(.init(now: begin, temperatureCelsius: 83, systemLoadWatts: 30, activeInference: true))
            XCTAssertEqual(engine.advance(.init(
                now: begin.addingTimeInterval(20), temperatureCelsius: 83,
                systemLoadWatts: 30, activeInference: true
            )).phase, .escort)
            let result = engine.advance(.init(
                now: begin.addingTimeInterval(21), temperatureCelsius: missing,
                systemLoadWatts: 30, activeInference: true
            ))
            XCTAssertEqual(result.phase, .systemAutomatic)
            XCTAssertEqual(result.command, .handBack)
        }
    }

    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    func testHighLoadMustStayHotBeforeStrongCoolingEngages() {
        var engine = makeEngine()
        let first = engine.advance(sample(at: 0, temperature: 80, watts: 30, inference: false))
        XCTAssertEqual(first.phase, .systemAutomatic)
        XCTAssertEqual(first.command, .none)
        let early = engine.advance(sample(at: 19, temperature: 82, watts: 28, inference: false))
        XCTAssertEqual(early.phase, .systemAutomatic)
        let engaged = engine.advance(sample(at: 20, temperature: 83, watts: 26, inference: false))
        XCTAssertEqual(engaged.phase, .escort)
        guard case .apply = engaged.command else {
            return XCTFail("expected an apply command")
        }
        XCTAssertNotNil(engaged.fanPercent)
    }

    func testActiveInferenceEngagesAndABrokenSustainWindowRestarts() {
        var engine = makeEngine()
        _ = engine.advance(sample(at: 0, temperature: 79, watts: nil, inference: true))
        _ = engine.advance(sample(at: 10, temperature: 60, watts: nil, inference: true))
        _ = engine.advance(sample(at: 10, temperature: 80, watts: nil, inference: true))
        let tooSoon = engine.advance(sample(at: 25, temperature: 81, watts: nil, inference: true))
        XCTAssertEqual(tooSoon.phase, .systemAutomatic)
        let engaged = engine.advance(sample(at: 30, temperature: 82, watts: nil, inference: true))
        XCTAssertEqual(engaged.phase, .escort)
    }

    func testCoolInferenceDoesNotEngage() {
        var engine = makeEngine()
        let step = engine.advance(sample(at: 120, temperature: 60, watts: 40, inference: true))
        XCTAssertEqual(step.phase, .systemAutomatic)
        XCTAssertEqual(step.command, .none)
    }

    func testHandBackWaitsForLoadToEndAndTheCoolingHold() {
        var engine = engagedEngine()
        let stillLoaded = engine.advance(sample(at: 30, temperature: 70, watts: 4, inference: true))
        XCTAssertEqual(stillLoaded.phase, .escort)
        let stillHot = engine.advance(sample(at: 40, temperature: 80, watts: 4, inference: false))
        XCTAssertEqual(stillHot.phase, .escort)
        let holding = engine.advance(sample(at: 50, temperature: 70, watts: 4, inference: false))
        XCTAssertEqual(holding.phase, .escort)
        let early = engine.advance(sample(at: 90, temperature: 69, watts: 4, inference: false))
        XCTAssertEqual(early.phase, .escort)
        let handed = engine.advance(sample(at: 95, temperature: 68, watts: nil, inference: false))
        XCTAssertEqual(handed.phase, .systemAutomatic)
        XCTAssertEqual(handed.command, .handBack)
        XCTAssertNil(handed.fanPercent)
    }

    func testDisablingAnEscortHandsControlBack() {
        var engine = engagedEngine()
        let step = engine.disable()
        XCTAssertEqual(step.command, .handBack)
        XCTAssertEqual(engine.advance(sample(at: 5, temperature: 90, watts: 40, inference: true)).phase, .systemAutomatic)
        XCTAssertEqual(engine.disable().command, .none)
    }

    func testInferenceActivityUsesMatcherDescriptors() {
        XCTAssertFalse(ThermalInferenceActivity.isActive(runtime: nil))
        XCTAssertFalse(ThermalInferenceActivity.isActive(runtime: .empty))
        XCTAssertFalse(ThermalInferenceActivity.isActive([]))
        XCTAssertTrue(ThermalInferenceActivity.isActive([
            ActiveLocalModelDescriptor(platform: .mlxServe, modelID: "local")
        ]))
        XCTAssertTrue(ThermalInferenceActivity.isActive([
            ActiveLocalModelDescriptor(platform: .ollama, modelID: "local")
        ]))
        XCTAssertTrue(ThermalInferenceActivity.isActive([
            ActiveLocalModelDescriptor(platform: .llamaCPP, modelPath: "/tmp/model.gguf")
        ]))
    }

    private func makeEngine() -> ThermalAutopilotEngine {
        ThermalAutopilotEngine(configuration: ThermalAutopilotConfiguration(
            enterTemperatureCelsius: 78,
            hysteresisCelsius: 4,
            enterSustain: 20,
            coolingHold: 45,
            highLoadWatts: 20,
            highLoadClearWatts: 12
        ))
    }

    private func engagedEngine() -> ThermalAutopilotEngine {
        var engine = makeEngine()
        _ = engine.advance(sample(at: 0, temperature: 85, watts: 30, inference: false))
        let engaged = engine.advance(sample(at: 20, temperature: 86, watts: 30, inference: false))
        XCTAssertEqual(engaged.phase, .escort)
        return engine
    }

    private func sample(
        at offset: TimeInterval,
        temperature: Double?,
        watts: Double?,
        inference: Bool
    ) -> ThermalAutopilotInput {
        ThermalAutopilotInput(
            now: start.addingTimeInterval(offset),
            temperatureCelsius: temperature,
            systemLoadWatts: watts,
            activeInference: inference
        )
    }
}

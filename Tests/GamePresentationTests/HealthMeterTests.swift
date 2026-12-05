import XCTest
import GamePresentation

/// The health meter has a fixed segment count regardless of the hit-point pool.
final class HealthMeterTests: XCTestCase {
    private func filled(_ health: Int, _ maxHealth: Int) -> Int? {
        HealthMeter.segments(health: health, maxHealth: maxHealth)?.filter { $0 }.count
    }

    func testMeterHasTenSegmentsForAnyPool() {
        XCTAssertEqual(HealthMeter.segmentCount, 10)
        XCTAssertEqual(HealthMeter.segments(health: 100, maxHealth: 100)?.count, 10)
        XCTAssertEqual(HealthMeter.segments(health: 130, maxHealth: 130)?.count, 10)
        XCTAssertEqual(HealthMeter.segments(health: 1, maxHealth: 3)?.count, 10)
    }

    func testFilledSegmentsUseCeilingSoNonzeroHealthShowsOne() {
        XCTAssertEqual(filled(100, 100), 10)
        XCTAssertEqual(filled(91, 100), 10)
        XCTAssertEqual(filled(90, 100), 9)
        XCTAssertEqual(filled(70, 100), 7)
        XCTAssertEqual(filled(1, 100), 1)
        XCTAssertEqual(filled(0, 100), 0)
        XCTAssertEqual(filled(130, 130), 10)
        XCTAssertEqual(filled(40, 130), 4) // ceil(400 / 130) = 4
    }

    func testFilledSegmentsClampToRange() {
        XCTAssertEqual(filled(-5, 100), 0)
        XCTAssertEqual(filled(250, 100), 10)
    }

    func testMeterHiddenWithoutRunOrMaxHealth() {
        XCTAssertNil(HealthMeter.segments(health: nil, maxHealth: 100))
        XCTAssertNil(HealthMeter.segments(health: 50, maxHealth: nil))
        XCTAssertNil(HealthMeter.segments(health: 50, maxHealth: 0))
    }

    #if canImport(SwiftUI)
    func testHUDControlsUsesTheSharedMeter() {
        XCTAssertEqual(HUDControls.healthSegments(health: 70, maxHealth: 100),
                       HealthMeter.segments(health: 70, maxHealth: 100))
        XCTAssertNil(HUDControls.healthSegments(health: nil, maxHealth: nil))
    }
    #endif
}

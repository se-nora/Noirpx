import XCTest
@testable import SimulationCore
@testable import Noirpx

final class SpatialAudioTests: XCTestCase {

    // MARK: - Constants

    // Test constants must match SpatialAudio enum
    private let panRadius: Float = 24.0
    private let maxDistance: Float = 60.0

    // MARK: - Tests

    func testAtListener() {
        let listener = CellPosition(x: 10, y: 10)
        let event = listener

        let mix = SpatialAudio.mix(eventPos: event, listenerPos: listener)

        XCTAssertEqual(mix.pan, 0.0, accuracy: 0.0001, "Pan should be 0 at listener position")
        XCTAssertEqual(mix.gain, 1.0, accuracy: 0.0001, "Gain should be 1 at listener position")
    }

    func testFarLeft() {
        let listener = CellPosition(x: 10, y: 10)
        let event = CellPosition(x: -20, y: 10) // 30 cells left of listener, > panRadius (24)

        let mix = SpatialAudio.mix(eventPos: event, listenerPos: listener)

        XCTAssertEqual(mix.pan, -1.0, accuracy: 0.0001, "Pan should be -1 (hard left) beyond panRadius")
        XCTAssertLessThan(mix.gain, 1.0, "Gain should be reduced by distance")
        XCTAssertGreaterThan(mix.gain, 0.0, "Gain should not be zero at this distance")
    }

    func testFarRight() {
        let listener = CellPosition(x: 10, y: 10)
        let event = CellPosition(x: 40, y: 10) // 30 cells right of listener, > panRadius (24)

        let mix = SpatialAudio.mix(eventPos: event, listenerPos: listener)

        XCTAssertEqual(mix.pan, 1.0, accuracy: 0.0001, "Pan should be 1 (hard right) beyond panRadius")
        XCTAssertLessThan(mix.gain, 1.0, "Gain should be reduced by distance")
        XCTAssertGreaterThan(mix.gain, 0.0, "Gain should not be zero at this distance")
    }

    func testBeyondMaxDistance() {
        let listener = CellPosition(x: 0, y: 0)
        let event = CellPosition(x: 60, y: 0) // Exactly at maxDistance
        let eventBeyond = CellPosition(x: 61, y: 0) // Beyond maxDistance

        let mixAt = SpatialAudio.mix(eventPos: event, listenerPos: listener)
        let mixBeyond = SpatialAudio.mix(eventPos: eventBeyond, listenerPos: listener)

        XCTAssertEqual(mixAt.gain, 0.0, accuracy: 0.0001, "Gain should be 0 at maxDistance")
        XCTAssertEqual(mixBeyond.gain, 0.0, accuracy: 0.0001, "Gain should be 0 beyond maxDistance")
    }

    func testDeterminism() {
        let listener = CellPosition(x: 123, y: 456)
        let event = CellPosition(x: 789, y: 1011)

        let first = SpatialAudio.mix(eventPos: event, listenerPos: listener)
        for _ in 0..<1000 {
            let next = SpatialAudio.mix(eventPos: event, listenerPos: listener)
            XCTAssertEqual(next.pan, first.pan, accuracy: 0.0, "Pan must be deterministic")
            XCTAssertEqual(next.gain, first.gain, accuracy: 0.0, "Gain must be deterministic")
        }
    }

    func testPanRadiusBoundary() {
        let listener = CellPosition(x: 0, y: 0)

        // Just inside panRadius
        let eventInside = CellPosition(x: Int(panRadius) - 1, y: 0)
        let mixInside = SpatialAudio.mix(eventPos: eventInside, listenerPos: listener)
        XCTAssertLessThan(mixInside.pan, 1.0, "Pan should not saturate just inside panRadius")
        XCTAssertGreaterThan(mixInside.pan, 0.0, "Pan should be positive")

        // Exactly at panRadius
        let eventAt = CellPosition(x: Int(panRadius), y: 0)
        let mixAt = SpatialAudio.mix(eventPos: eventAt, listenerPos: listener)
        XCTAssertEqual(mixAt.pan, 1.0, accuracy: 0.0001, "Pan should saturate at panRadius")

        // Just outside panRadius
        let eventOutside = CellPosition(x: Int(panRadius) + 1, y: 0)
        let mixOutside = SpatialAudio.mix(eventPos: eventOutside, listenerPos: listener)
        XCTAssertEqual(mixOutside.pan, 1.0, accuracy: 0.0001, "Pan should stay saturated beyond panRadius")
    }

    func testMaxDistanceBoundary() {
        let listener = CellPosition(x: 0, y: 0)

        // Just inside maxDistance
        let eventInside = CellPosition(x: Int(maxDistance) - 1, y: 0)
        let mixInside = SpatialAudio.mix(eventPos: eventInside, listenerPos: listener)
        XCTAssertGreaterThan(mixInside.gain, 0.0, "Gain should be > 0 just inside maxDistance")

        // Exactly at maxDistance
        let eventAt = CellPosition(x: Int(maxDistance), y: 0)
        let mixAt = SpatialAudio.mix(eventPos: eventAt, listenerPos: listener)
        XCTAssertEqual(mixAt.gain, 0.0, accuracy: 0.0001, "Gain should be 0 at maxDistance")

        // Just outside maxDistance
        let eventOutside = CellPosition(x: Int(maxDistance) + 1, y: 0)
        let mixOutside = SpatialAudio.mix(eventPos: eventOutside, listenerPos: listener)
        XCTAssertEqual(mixOutside.gain, 0.0, accuracy: 0.0001, "Gain should stay 0 beyond maxDistance")
    }

    func testVerticalDistanceOnly() {
        let listener = CellPosition(x: 10, y: 10)
        let event = CellPosition(x: 10, y: 40) // Same x, 30 cells vertical

        let mix = SpatialAudio.mix(eventPos: event, listenerPos: listener)

        XCTAssertEqual(mix.pan, 0.0, accuracy: 0.0001, "Pan should be 0 for vertical-only offset")
        XCTAssertLessThan(mix.gain, 1.0, "Gain should be reduced by vertical distance")
        XCTAssertGreaterThan(mix.gain, 0.0, "Gain should not be zero at this distance")
    }

    func testNegativeCoordinates() {
        let listener = CellPosition(x: -100, y: -100)
        let event = CellPosition(x: -150, y: -150)

        let mix = SpatialAudio.mix(eventPos: event, listenerPos: listener)

        XCTAssertEqual(mix.pan, -1.0, accuracy: 0.0001, "Pan should work with negative coordinates")
        XCTAssertLessThan(mix.gain, 1.0, "Gain should work with negative coordinates")
        XCTAssertGreaterThanOrEqual(mix.gain, 0.0, "Gain should be clamped to [0,1]")
    }

    func testConstantsPositive() {
        XCTAssertGreaterThan(SpatialAudio.panRadius, 0, "panRadius must be > 0")
        XCTAssertGreaterThan(SpatialAudio.maxDistance, 0, "maxDistance must be > 0")
    }
}
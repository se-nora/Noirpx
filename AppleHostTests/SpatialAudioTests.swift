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

    // MARK: - mix3D tests (Doppler shift)

    func testMix3DStationarySourceAndListener() {
        let listener = CellPosition(x: 10, y: 10)
        let event = CellPosition(x: 34, y: 10) // 24 cells right
        let eventVel = CellVelocity.zero
        let listenerVel = CellVelocity.zero

        let mix3D = SpatialAudio.mix3D(eventPos: event, eventVel: eventVel, listenerPos: listener, listenerVel: listenerVel)

        XCTAssertEqual(mix3D.pan, 1.0, accuracy: 0.0001, "Pan should be +1.0 at panRadius")
        XCTAssertEqual(mix3D.gain, 0.6, accuracy: 0.0001, "Gain should be 0.6 at distance 24")
        XCTAssertEqual(mix3D.dopplerShift, 1.0, accuracy: 0.0001, "Doppler shift should be 1.0 for stationary source and listener")
    }

    func testMix3DSourceApproachingAt20() {
        let listener = CellPosition(x: 10, y: 10)
        let event = CellPosition(x: 34, y: 10) // 24 cells right
        let eventVel = CellVelocity(dx: -20, dy: 0) // Moving left (toward listener)
        let listenerVel = CellVelocity.zero

        let mix3D = SpatialAudio.mix3D(eventPos: event, eventVel: eventVel, listenerPos: listener, listenerVel: listenerVel)

        // vs = dot((-20, 0), (1, 0)) = -20 (negative = approaching)
        // shift = (60 + 0) / (60 - (-20)) = 60/80 = 0.75... wait
        // Unit vector from source to listener is (-1, 0) because source is right of listener
        // dx = 34-10 = 24, so u = (-1, 0)
        // vs = dot(eventVel, u) = dot((-20, 0), (-1, 0)) = 20 (approaching)
        // shift = (60 + 0) / (60 - 20) = 60/40 = 1.5
        XCTAssertEqual(mix3D.dopplerShift, 1.5, accuracy: 0.0001, "Approaching at 20 cells/tick should give 1.5x shift")
    }

    func testMix3DSourceRecedingAt20() {
        let listener = CellPosition(x: 10, y: 10)
        let event = CellPosition(x: 34, y: 10) // 24 cells right
        let eventVel = CellVelocity(dx: 20, dy: 0) // Moving right (away from listener)
        let listenerVel = CellVelocity.zero

        let mix3D = SpatialAudio.mix3D(eventPos: event, eventVel: eventVel, listenerPos: listener, listenerVel: listenerVel)

        // Unit vector from source to listener is (-1, 0)
        // vs = dot((20, 0), (-1, 0)) = -20 (receding)
        // shift = (60 + 0) / (60 - (-20)) = 60/80 = 0.75
        XCTAssertEqual(mix3D.dopplerShift, 0.75, accuracy: 0.0001, "Receding at 20 cells/tick should give 0.75x shift")
    }

    func testMix3DSourceApproachingAt40ClampsToMax() {
        let listener = CellPosition(x: 10, y: 10)
        let event = CellPosition(x: 34, y: 10)
        let eventVel = CellVelocity(dx: -40, dy: 0) // Moving left fast (toward listener)
        let listenerVel = CellVelocity.zero

        let mix3D = SpatialAudio.mix3D(eventPos: event, eventVel: eventVel, listenerPos: listener, listenerVel: listenerVel)

        // vs = dot((-40, 0), (-1, 0)) = 40 (approaching)
        // shift = 60 / (60 - 40) = 60/20 = 3.0 → clamped to 2.0
        XCTAssertEqual(mix3D.dopplerShift, SpatialAudio.maxDopplerShift, accuracy: 0.0001, "Approaching at 40 cells/tick should clamp to maxDopplerShift")
    }

    func testMix3DSourceRecedingAt100ClampsToMin() {
        let listener = CellPosition(x: 10, y: 10)
        let event = CellPosition(x: 34, y: 10)
        let eventVel = CellVelocity(dx: 100, dy: 0) // Moving right fast (away from listener)
        let listenerVel = CellVelocity.zero

        let mix3D = SpatialAudio.mix3D(eventPos: event, eventVel: eventVel, listenerPos: listener, listenerVel: listenerVel)

        // vs = dot((100, 0), (-1, 0)) = -100 (receding)
        // shift = 60 / (60 - (-100)) = 60/160 = 0.375 → clamped to 0.5
        XCTAssertEqual(mix3D.dopplerShift, SpatialAudio.minDopplerShift, accuracy: 0.0001, "Receding at 100 cells/tick should clamp to minDopplerShift")
    }

    func testMix3DSourceAtSpeedOfSoundApproaching() {
        let listener = CellPosition(x: 10, y: 10)
        let event = CellPosition(x: 34, y: 10)
        let eventVel = CellVelocity(dx: -60, dy: 0) // Moving left at speed of sound
        let listenerVel = CellVelocity.zero

        let mix3D = SpatialAudio.mix3D(eventPos: event, eventVel: eventVel, listenerPos: listener, listenerVel: listenerVel)

        // vs = 60, denominator = 60 - 60 = 0 → maxDopplerShift
        XCTAssertEqual(mix3D.dopplerShift, SpatialAudio.maxDopplerShift, accuracy: 0.0001, "Source at speed of sound toward listener should give maxDopplerShift")
    }

    func testMix3DSourceAboveSpeedOfSoundApproaching() {
        let listener = CellPosition(x: 10, y: 10)
        let event = CellPosition(x: 34, y: 10)
        let eventVel = CellVelocity(dx: -100, dy: 0) // Moving left faster than sound
        let listenerVel = CellVelocity.zero

        let mix3D = SpatialAudio.mix3D(eventPos: event, eventVel: eventVel, listenerPos: listener, listenerVel: listenerVel)

        // vs = 100, denominator = 60 - 100 = -40 (negative) → maxDopplerShift
        XCTAssertEqual(mix3D.dopplerShift, SpatialAudio.maxDopplerShift, accuracy: 0.0001, "Source above speed of sound toward listener should give maxDopplerShift")
    }

    func testMix3DVelocityPerpendicularToLineOfSight() {
        let listener = CellPosition(x: 10, y: 10)
        let event = CellPosition(x: 34, y: 10)
        let eventVel = CellVelocity(dx: 0, dy: 20) // Moving vertically (perpendicular to line of sight)
        let listenerVel = CellVelocity.zero

        let mix3D = SpatialAudio.mix3D(eventPos: event, eventVel: eventVel, listenerPos: listener, listenerVel: listenerVel)

        // u = (-1, 0), vs = dot((0, 20), (-1, 0)) = 0
        // shift = (60 + 0) / (60 - 0) = 1.0
        XCTAssertEqual(mix3D.dopplerShift, 1.0, accuracy: 0.0001, "Perpendicular velocity should give no Doppler shift")
    }

    func testMix3DZeroDistance() {
        let listener = CellPosition(x: 10, y: 10)
        let event = CellPosition(x: 10, y: 10)
        let eventVel = CellVelocity(dx: 20, dy: 0)
        let listenerVel = CellVelocity.zero

        let mix3D = SpatialAudio.mix3D(eventPos: event, eventVel: eventVel, listenerPos: listener, listenerVel: listenerVel)

        XCTAssertEqual(mix3D.pan, 0.0, accuracy: 0.0001)
        XCTAssertEqual(mix3D.gain, 1.0, accuracy: 0.0001)
        XCTAssertEqual(mix3D.dopplerShift, 1.0, accuracy: 0.0001, "Zero distance should give 1.0 Doppler shift regardless of velocity")
    }

    func testMix3DListenerMovingTowardStationarySource() {
        let listener = CellPosition(x: 10, y: 10)
        let event = CellPosition(x: 34, y: 10)
        let eventVel = CellVelocity.zero
        let listenerVel = CellVelocity(dx: 30, dy: 0) // Listener moving right (toward source)

        let mix3D = SpatialAudio.mix3D(eventPos: event, eventVel: eventVel, listenerPos: listener, listenerVel: listenerVel)

        // u = (-1, 0), vl = -dot((30, 0), (-1, 0)) = -(-30) = 30
        // shift = (60 + 30) / (60 - 0) = 90/60 = 1.5
        XCTAssertEqual(mix3D.dopplerShift, 1.5, accuracy: 0.0001, "Listener moving toward stationary source at 30 cells/tick should give 1.5x shift")
    }

    func testMix3DNegativeCoordinates() {
        let listener = CellPosition(x: -100, y: -100)
        let event = CellPosition(x: -124, y: -100) // 24 cells left of listener
        let eventVel = CellVelocity(dx: 20, dy: 0) // Moving right (toward listener)
        let listenerVel = CellVelocity.zero

        let mix3D = SpatialAudio.mix3D(eventPos: event, eventVel: eventVel, listenerPos: listener, listenerVel: listenerVel)

        // Mirror of positive case: event at -124, listener at -100
        // dx = -24, u = (1, 0), vs = dot((20, 0), (1, 0)) = 20 (approaching)
        // shift = 60 / (60 - 20) = 1.5
        XCTAssertEqual(mix3D.dopplerShift, 1.5, accuracy: 0.0001, "Negative coordinates should mirror positive case")
        XCTAssertEqual(mix3D.pan, -1.0, accuracy: 0.0001, "Pan should be -1 for left")
    }

    func testMix3DDeterminism() {
        let listener = CellPosition(x: 123, y: 456)
        let event = CellPosition(x: 789, y: 1011)
        let eventVel = CellVelocity(dx: 15, dy: -20)
        let listenerVel = CellVelocity(dx: 5, dy: 10)

        let first = SpatialAudio.mix3D(eventPos: event, eventVel: eventVel, listenerPos: listener, listenerVel: listenerVel)
        for _ in 0..<1000 {
            let next = SpatialAudio.mix3D(eventPos: event, eventVel: eventVel, listenerPos: listener, listenerVel: listenerVel)
            XCTAssertEqual(next.pan, first.pan, accuracy: 0.0, "Pan must be deterministic")
            XCTAssertEqual(next.gain, first.gain, accuracy: 0.0, "Gain must be deterministic")
            XCTAssertEqual(next.dopplerShift, first.dopplerShift, accuracy: 0.0, "Doppler shift must be deterministic")
        }
    }

    func testMix3DPanAndGainMatchMix() {
        let testCases: [(CellPosition, CellPosition)] = [
            (CellPosition(x: 10, y: 10), CellPosition(x: 10, y: 10)),
            (CellPosition(x: 0, y: 0), CellPosition(x: 10, y: 10)),
            (CellPosition(x: 5, y: 5), CellPosition(x: 10, y: 10)),
            (CellPosition(x: 34, y: 10), CellPosition(x: 10, y: 10)),
            (CellPosition(x: -14, y: 10), CellPosition(x: 10, y: 10)),
            (CellPosition(x: 10, y: 40), CellPosition(x: 10, y: 10)),
            (CellPosition(x: 60, y: 0), CellPosition(x: 0, y: 0)),
            (CellPosition(x: 80, y: 0), CellPosition(x: 0, y: 0)),
            (CellPosition(x: -100, y: -100), CellPosition(x: -150, y: -150)),
            (CellPosition(x: 24, y: 0), CellPosition(x: 0, y: 0)),
            (CellPosition(x: 0, y: 24), CellPosition(x: 0, y: 0)),
            (CellPosition(x: 30, y: 40), CellPosition(x: 0, y: 0)),
            (CellPosition(x: -30, y: -40), CellPosition(x: 0, y: 0)),
            (CellPosition(x: 12, y: 5), CellPosition(x: 10, y: 10)),
            (CellPosition(x: 22, y: 15), CellPosition(x: 10, y: 10)),
            (CellPosition(x: 50, y: 50), CellPosition(x: 0, y: 0)),
            (CellPosition(x: 1, y: 2), CellPosition(x: 0, y: 0)),
            (CellPosition(x: 100, y: 100), CellPosition(x: 50, y: 50)),
            (CellPosition(x: -50, y: 50), CellPosition(x: 0, y: 0)),
            (CellPosition(x: 50, y: -50), CellPosition(x: 0, y: 0)),
            (CellPosition(x: -50, y: -50), CellPosition(x: 0, y: 0)),
        ]

        for (event, listener) in testCases {
            let mix = SpatialAudio.mix(eventPos: event, listenerPos: listener)
            let mix3D = SpatialAudio.mix3D(eventPos: event, eventVel: .zero, listenerPos: listener, listenerVel: .zero)

            XCTAssertEqual(mix3D.pan, mix.pan, accuracy: 0.0001, "Pan must match mix for event=\(event), listener=\(listener)")
            XCTAssertEqual(mix3D.gain, mix.gain, accuracy: 0.0001, "Gain must match mix for event=\(event), listener=\(listener)")
        }
    }
}
import XCTest
@testable import SimulationCore
@testable import Noirpx

final class AudioEngineListenerSmoothingTests: XCTestCase {

    private func makeEngine() -> AudioEngine {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
        engine.setDrainEnabled(false)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)
        return engine
    }

    private func cell(_ x: Int, _ y: Int) -> CellPosition {
        CellPosition(x: x, y: y)
    }

    // MARK: - Convergence

    func testStepResponseConvergesWithDefaultHalfLife() {
        let engine = makeEngine()
        XCTAssertEqual(engine.listenerSmoothingHalfLifeTicks, 6)
        engine.updateListener(target: cell(0, 10), tick: 0)
        var at30: Float = 0
        var at45: Float = 0
        for tick in 1...45 {
            engine.updateListener(target: cell(100, 10), tick: UInt64(tick))
            if tick == 30 { at30 = engine.smoothedListenerPosition?.x ?? 0 }
            if tick == 45 { at45 = engine.smoothedListenerPosition?.x ?? 0 }
        }
        XCTAssertEqual(at30, 100, accuracy: 5)
        XCTAssertEqual(at45, 100, accuracy: 1)
    }

    func testHugeFrameSkipConvergesWithoutSpike() throws {
        let engine = makeEngine()
        engine.updateListener(target: cell(0, 10), tick: 0)
        engine.updateListener(target: cell(1000, 10), tick: 1_000_000)
        let position = try XCTUnwrap(engine.smoothedListenerPosition)
        XCTAssertEqual(position.x, 1000, accuracy: 0.01)
        XCTAssertEqual(position.y, 10, accuracy: 0.01)
        let velocity = engine.smoothedListenerVelocity
        XCTAssertLessThan(abs(velocity.x), 0.01)
        XCTAssertLessThan(abs(velocity.y), 0.01)
        XCTAssertEqual(engine.listenerPosition, cell(1000, 10))
        XCTAssertEqual(engine.listenerVelocity, .zero)
    }

    // MARK: - Frame-rate independence

    func testOneCallSpanningThirtyTicksEqualsThirtySingleTickCalls() {
        let single = makeEngine()
        let batched = makeEngine()
        single.updateListener(target: cell(0, 10), tick: 0)
        batched.updateListener(target: cell(0, 10), tick: 0)
        for tick in 1...30 {
            single.updateListener(target: cell(100, 40), tick: UInt64(tick))
        }
        batched.updateListener(target: cell(100, 40), tick: 30)

        XCTAssertEqual(batched.smoothedListenerPosition, single.smoothedListenerPosition)
        XCTAssertEqual(batched.smoothedListenerVelocity, single.smoothedListenerVelocity)
        XCTAssertEqual(batched.listenerPosition, single.listenerPosition)
        XCTAssertEqual(batched.listenerVelocity, single.listenerVelocity)
    }

    func testSameTickRepeatIsIdempotent() {
        let engine = makeEngine()
        engine.updateListener(target: cell(0, 10), tick: 0)
        engine.updateListener(target: cell(100, 10), tick: 5)
        let position = engine.smoothedListenerPosition
        let velocity = engine.smoothedListenerVelocity
        let published = engine.listenerPosition
        let publishedVelocity = engine.listenerVelocity

        engine.updateListener(target: cell(500, 90), tick: 5)

        XCTAssertEqual(engine.smoothedListenerPosition, position)
        XCTAssertEqual(engine.smoothedListenerVelocity, velocity)
        XCTAssertEqual(engine.listenerPosition, published)
        XCTAssertEqual(engine.listenerVelocity, publishedVelocity)
    }

    func testEveryTickAndEveryOtherTickAgreeAtCommonTicks() {
        // The target holds still across each pair of ticks, so both runs apply
        // the same target to the same steps.
        func target(_ tick: Int) -> CellPosition {
            let pair = (tick + 1) / 2
            return CellPosition(x: 7 * pair, y: 10 + 5 * (pair % 3))
        }
        let everyTick = makeEngine()
        let everyOther = makeEngine()
        everyTick.updateListener(target: target(0), tick: 0)
        everyOther.updateListener(target: target(0), tick: 0)
        for tick in 1...60 {
            everyTick.updateListener(target: target(tick), tick: UInt64(tick))
            guard tick % 2 == 0 else { continue }
            everyOther.updateListener(target: target(tick), tick: UInt64(tick))
            XCTAssertEqual(everyOther.smoothedListenerPosition, everyTick.smoothedListenerPosition, "tick \(tick)")
            XCTAssertEqual(everyOther.smoothedListenerVelocity, everyTick.smoothedListenerVelocity, "tick \(tick)")
            XCTAssertEqual(everyOther.listenerPosition, everyTick.listenerPosition, "tick \(tick)")
            XCTAssertEqual(everyOther.listenerVelocity, everyTick.listenerVelocity, "tick \(tick)")
        }
    }

    func testTwoEnginesFedTheSameSequenceAgree() {
        let first = makeEngine()
        let second = makeEngine()
        let sequence: [(Int, Int, UInt64)] = [
            (0, 10, 0), (4, 10, 1), (9, 12, 2), (9, 12, 5), (30, 3, 6), (-20, 3, 40), (-20, 90, 41), (7, 7, 300)
        ]
        for (x, y, tick) in sequence {
            first.updateListener(target: cell(x, y), tick: tick)
            second.updateListener(target: cell(x, y), tick: tick)
            XCTAssertEqual(first.smoothedListenerPosition, second.smoothedListenerPosition)
            XCTAssertEqual(first.smoothedListenerVelocity, second.smoothedListenerVelocity)
            XCTAssertEqual(first.listenerPosition, second.listenerPosition)
            XCTAssertEqual(first.listenerVelocity, second.listenerVelocity)
        }
    }

    // MARK: - Pan continuity

    func testPanSweepAtTwoCellsPerTickHasNoPerTickJump() {
        let engine = makeEngine()
        let event = cell(80, 10)
        for tick in 0...80 {
            engine.updateListener(target: cell(2 * tick, 10), tick: UInt64(tick))
            engine.play(.playerHurt(position: event, damage: 1, tick: UInt64(tick)))
        }
        let pans = engine.pendingItems.map(\.pan)
        XCTAssertEqual(pans.count, 81)
        for index in 1..<pans.count {
            XCTAssertLessThan(abs(pans[index] - pans[index - 1]), 0.1, "tick \(index)")
        }
    }

    func testTwentyCellStepHasNoPerTickPanJump() throws {
        // The 0.1 per-tick pan bound (2.4 cells) holds only for steps of about 20 cells or
        // less from an integer seed: the first smoothed move is alpha * D and later ones are
        // at most alpha * (1 - alpha) * D. A published jump of 3 cells (0.125 pan) becomes
        // possible once alpha * (1 - alpha) * D > 2, that is D > 20.6.
        let engine = makeEngine()
        let event = cell(10, 10)
        engine.updateListener(target: cell(0, 10), tick: 0)
        engine.play(.playerHurt(position: event, damage: 1, tick: 0))
        for tick in 1...120 {
            engine.updateListener(target: cell(20, 10), tick: UInt64(tick))
            engine.play(.playerHurt(position: event, damage: 1, tick: UInt64(tick)))
        }
        let pans = engine.pendingItems.map(\.pan)
        XCTAssertEqual(pans.count, 121)
        for index in 1..<pans.count {
            XCTAssertLessThan(abs(pans[index] - pans[index - 1]), 0.1, "tick \(index)")
        }
        XCTAssertEqual(try XCTUnwrap(pans.last), -10.0 / 24.0, accuracy: 0.001)
    }

    // MARK: - Velocity

    func testConstantWalkingSpeedGivesMatchingVelocity() {
        let engine = makeEngine()
        for tick in 0...100 {
            engine.updateListener(target: cell(3 * tick, 10), tick: UInt64(tick))
        }
        XCTAssertEqual(engine.smoothedListenerVelocity.x, 3.0, accuracy: 0.15)
        XCTAssertEqual(engine.smoothedListenerVelocity.y, 0.0, accuracy: 0.0001)
        XCTAssertEqual(engine.listenerVelocity, CellVelocity(dx: 3, dy: 0))
    }

    func testNilTargetBackwardTickAndNilSetterGiveZeroVelocity() throws {
        func walkingEngine() -> AudioEngine {
            let engine = makeEngine()
            for tick in 0...50 {
                engine.updateListener(target: cell(3 * tick, 10), tick: UInt64(tick))
            }
            XCTAssertEqual(engine.listenerVelocity, CellVelocity(dx: 3, dy: 0))
            return engine
        }

        let cleared = walkingEngine()
        cleared.updateListener(target: nil, tick: 51)
        XCTAssertNil(cleared.listenerPosition)
        XCTAssertEqual(cleared.listenerVelocity, .zero)
        XCTAssertNil(cleared.smoothedListenerPosition)
        XCTAssertEqual(cleared.smoothedListenerVelocity, .zero)

        let setterNil = walkingEngine()
        setterNil.listenerPosition = nil
        XCTAssertNil(setterNil.listenerPosition)
        XCTAssertEqual(setterNil.listenerVelocity, .zero)
        XCTAssertNil(setterNil.smoothedListenerPosition)
        XCTAssertEqual(setterNil.smoothedListenerVelocity, .zero)

        let rewound = walkingEngine()
        rewound.updateListener(target: cell(500, 7), tick: 10)
        XCTAssertEqual(rewound.listenerPosition, cell(500, 7))
        XCTAssertEqual(rewound.listenerVelocity, .zero)
        XCTAssertEqual(rewound.smoothedListenerVelocity, .zero)
        rewound.updateListener(target: cell(500, 7), tick: 11)
        XCTAssertEqual(rewound.listenerPosition, cell(500, 7))
        XCTAssertEqual(rewound.listenerVelocity, .zero)
        XCTAssertEqual(try XCTUnwrap(rewound.smoothedListenerPosition).x, 500)
    }

    // MARK: - Hard setter

    func testHardSetterPublishesImmediatelyAndClearsSmoothing() {
        let engine = makeEngine()
        engine.updateListener(target: cell(0, 10), tick: 0)
        engine.updateListener(target: cell(100, 10), tick: 3)
        XCTAssertNotNil(engine.smoothedListenerPosition)

        engine.listenerPosition = cell(40, 41)
        XCTAssertEqual(engine.listenerPosition, cell(40, 41))
        XCTAssertNil(engine.smoothedListenerPosition)
        XCTAssertEqual(engine.smoothedListenerVelocity, .zero)

        // The next update seeds at its target even with a later tick.
        engine.updateListener(target: cell(900, 2), tick: 4)
        XCTAssertEqual(engine.listenerPosition, cell(900, 2))
        XCTAssertEqual(engine.listenerVelocity, .zero)
    }

    func testHardSetterKeepsVelocityForNonNilPositionAndZeroesItForNil() {
        let engine = makeEngine()
        let velocity = CellVelocity(dx: 5, dy: -2)
        engine.listenerPosition = cell(1, 2)
        engine.listenerVelocity = velocity
        engine.listenerPosition = cell(3, 4)
        XCTAssertEqual(engine.listenerVelocity, velocity)
        engine.listenerPosition = nil
        XCTAssertEqual(engine.listenerVelocity, .zero)
    }

    // MARK: - Half-life

    func testHalfLifeIsClamped() {
        let engine = makeEngine()
        let cases: [(Int, Int)] = [(0, 1), (-5, 1), (601, 600), (Int.max, 600), (1, 1), (600, 600), (6, 6)]
        for (requested, expected) in cases {
            engine.listenerSmoothingHalfLifeTicks = requested
            XCTAssertEqual(engine.listenerSmoothingHalfLifeTicks, expected, "requested \(requested)")
        }
    }

    func testHalfLifeOneHalvesTheDistancePerTick() throws {
        let engine = makeEngine()
        engine.listenerSmoothingHalfLifeTicks = 1
        engine.updateListener(target: cell(0, 0), tick: 0)
        engine.updateListener(target: cell(100, 0), tick: 1)
        XCTAssertEqual(try XCTUnwrap(engine.smoothedListenerPosition).x, 50)
    }

    func testHalfLifeSixHundredHalvesTheDistanceInSixHundredTicks() throws {
        let engine = makeEngine()
        engine.listenerSmoothingHalfLifeTicks = 600
        engine.updateListener(target: cell(0, 0), tick: 0)
        engine.updateListener(target: cell(100, 0), tick: 600)
        XCTAssertEqual(try XCTUnwrap(engine.smoothedListenerPosition).x, 50, accuracy: 0.5)
    }

    func testChangingHalfLifeKeepsSmoothedState() {
        let engine = makeEngine()
        engine.updateListener(target: cell(0, 0), tick: 0)
        engine.updateListener(target: cell(100, 0), tick: 4)
        let position = engine.smoothedListenerPosition
        engine.listenerSmoothingHalfLifeTicks = 20
        XCTAssertEqual(engine.smoothedListenerPosition, position)
    }

    // MARK: - Doppler and spatial mix

    func testWalkingListenerShiftsRateForApproachingAndRecedingSources() throws {
        let engine = makeEngine()
        for tick in 0...50 {
            engine.updateListener(target: cell(3 * tick, 10), tick: UInt64(tick))
        }
        XCTAssertEqual(engine.listenerVelocity, CellVelocity(dx: 3, dy: 0))
        let listener = try XCTUnwrap(engine.listenerPosition)
        XCTAssertEqual(listener, cell(126, 10))

        // Source 30 cells ahead: u = (-1, 0), vl = +3, rate (60 + 3) / 60.
        engine.play(.materialContact(material: .water, secondaryMaterial: nil,
                                     position: cell(listener.x + 30, 10), intensity: 255, tick: 50))
        // Source 30 cells behind: u = (1, 0), vl = -3, rate (60 - 3) / 60.
        engine.play(.materialContact(material: .water, secondaryMaterial: nil,
                                     position: cell(listener.x - 30, 10), intensity: 255, tick: 50))

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].rate, 63.0 / 60.0, accuracy: 1e-6)
        XCTAssertEqual(items[1].rate, 57.0 / 60.0, accuracy: 1e-6)
    }

    /// Pins a known tradeoff, not a target behavior: while the body walks, the listener
    /// trails the body center, so the player's own sounds pan, shift and attenuate as if
    /// they came from slightly ahead of the listener.
    func testOwnEventTrailsBodyCenterWhileWalking() throws {
        let engine = makeEngine()
        for tick in 0...60 {
            engine.updateListener(target: cell(tick, 10), tick: UInt64(tick))
        }
        XCTAssertEqual(engine.listenerPosition, cell(52, 10))
        XCTAssertEqual(engine.listenerVelocity, CellVelocity(dx: 1, dy: 0))

        engine.play(.playerHurt(position: cell(60, 10), damage: 1, tick: 60))

        engine.listenerPosition = cell(60, 10)
        engine.listenerVelocity = .zero
        engine.play(.playerHurt(position: cell(60, 10), damage: 1, tick: 61))

        let items = engine.pendingItems
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].pan, 8.0 / 24.0, accuracy: 1e-6)
        XCTAssertEqual(items[0].rate, 61.0 / 60.0, accuracy: 1e-6)
        XCTAssertEqual(items[0].volume, items[1].volume * (1 - 8.0 / 60.0), accuracy: 1e-6)
        XCTAssertEqual(items[1].pan, 0)
        XCTAssertEqual(items[1].rate, 1)
        XCTAssertGreaterThan(items[1].volume, 0)
    }
}

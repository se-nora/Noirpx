import XCTest
import GamePresentation

/// Tests for the fixed-capacity ring buffer used by host telemetry and the
/// additive sim-vs-wall ratio exposure on `FixedTickScheduler`.
final class HostTelemetryTests: XCTestCase {
    // MARK: - RingBuffer

    func testRingBufferKeepsInsertionOrderBeforeFull() {
        var buffer = RingBuffer<Int>(capacity: 5, defaultValue: 0)
        XCTAssertTrue(buffer.isEmpty)
        for value in 1...3 { buffer.append(value) }
        XCTAssertEqual(buffer.currentCount, 3)
        XCTAssertFalse(buffer.isFull)
        XCTAssertEqual(buffer.elements, [1, 2, 3])
    }

    func testRingBufferWrapsAndOverwritesOldest() {
        var buffer = RingBuffer<Int>(capacity: 5, defaultValue: 0)
        for value in 1...5 { buffer.append(value) }
        XCTAssertEqual(buffer.currentCount, 5)
        XCTAssertTrue(buffer.isFull)
        XCTAssertEqual(buffer.elements, [1, 2, 3, 4, 5])

        buffer.append(6)
        buffer.append(7)
        XCTAssertEqual(buffer.currentCount, 5)
        XCTAssertEqual(buffer.elements, [3, 4, 5, 6, 7])
    }

    func testRingBufferCapacitySixHundredDropsOldest() {
        var buffer = RingBuffer<UInt64>(capacity: 600, defaultValue: 0)
        for value in 0..<700 { buffer.append(UInt64(value)) }
        XCTAssertEqual(buffer.currentCount, 600)
        XCTAssertEqual(buffer.elements.first, 100)
        XCTAssertEqual(buffer.elements.last, 699)
    }

    // MARK: - FixedTickScheduler sim-vs-wall ratio

    func testSimulatedToWallRatioIsOneAtSteadySixtyHertz() {
        var scheduler = FixedTickScheduler()
        var t = 0.0
        _ = scheduler.steps(at: t) // establishes baseline
        for _ in 0..<600 {
            t += 1.0 / 60.0
            let steps = scheduler.steps(at: t)
            XCTAssertEqual(steps, 1)
        }
        // One tick per callback at exactly 60 Hz => simulated == wall.
        XCTAssertEqual(scheduler.simulatedToWallRatio, 1.0, accuracy: 0.01)
    }

    func testSimulatedToWallRatioDropsWhenCapped() {
        var scheduler = FixedTickScheduler()
        _ = scheduler.steps(at: 0)
        // A 1-second gap: steps are capped at 4, so simulated time (4/60s)
        // is far below the 1 second of wall time that elapsed.
        _ = scheduler.steps(at: 1.0)
        XCTAssertLessThan(scheduler.simulatedToWallRatio, 1.0)
    }

    func testSimulatedToWallRatioResetsToZero() {
        var scheduler = FixedTickScheduler()
        _ = scheduler.steps(at: 0)
        _ = scheduler.steps(at: 1.0 / 30.0)
        scheduler.reset()
        XCTAssertEqual(scheduler.simulatedToWallRatio, 0)
        XCTAssertEqual(scheduler.totalSteps, 0)
        XCTAssertEqual(scheduler.totalWallTime, 0)
    }

    func testStepsBehaviorUnchangedByCounters() {
        // Mirrors testSchedulerCapsCatchUpAndResetsBaseline in
        // GamePresentationTests to prove the additive counters do not alter
        // step semantics.
        var scheduler = FixedTickScheduler()
        XCTAssertEqual(scheduler.steps(at: 0), 0)
        XCTAssertEqual(scheduler.steps(at: 1), 4)
        XCTAssertEqual(scheduler.steps(at: 1), 0)
        scheduler.reset()
        XCTAssertEqual(scheduler.steps(at: 100), 0)
        XCTAssertEqual(scheduler.steps(at: 100 + 1.0 / 30), 2)
    }

    func testTotalStepsTracksReturnedStepCount() {
        var scheduler = FixedTickScheduler()
        _ = scheduler.steps(at: 0)
        let a = scheduler.steps(at: 1.0 / 60.0)
        let b = scheduler.steps(at: 2.0 / 60.0)
        XCTAssertEqual(scheduler.totalSteps, UInt64(a + b))
    }
}
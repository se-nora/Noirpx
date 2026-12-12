import XCTest
@testable import SimulationCore

/// Deterministic replay of a streamed run: the same seed, start and inputs
/// give the same final state, whatever the worker count.
///
/// The replay key is (seed, start, input sequence, install budget, build).
/// The script starts on the spawn pad, follows `DescentController` for 400
/// ticks, paints a 20-cell sand stroke in the spawn room on tick 10 and
/// presses jump on fixed ticks. Two workers-1 runs and every count of
/// `phasedReplayWorkerCounts` must end in the same state.
final class StreamedRunReplayTests: XCTestCase {
    /// The `StreamedRunTests` fixture seed: its spawn room has a pad.
    static let seed: UInt64 = StreamedRunTests.seed
    static let ticks = 400
    static let strokeTick = 10
    static let jumpTicks: Set<Int> = [30, 31, 90, 200, 333]

    /// The scripted run on `workers` workers, the number of stroke cells
    /// painted, and the most units any phase of any tick ran. Checks after
    /// every tick that the run published only resident chunks.
    static func scriptedRun(seed: UInt64 = seed, stroke: Bool = true, workers: Int = 1) throws
        -> (run: StreamedRun, painted: Int, maxUnitsPerPhase: Int) {
        var run = try StreamedRun(seed: seed, workers: workers)
        var controller = DescentController(generator: run.world.generator)
        var painted = 0
        var maxUnitsPerPhase = 0
        for tick in 1...ticks {
            if stroke && tick == strokeTick {
                for x in (run.spawn.x - 10)..<(run.spawn.x + 10) {
                    if try run.paint(.sand, at: CellPosition(x: x, y: run.spawn.y + 20)) {
                        painted += 1
                    }
                }
            }
            let input = controller.input(for: run.character)
            try run.advance(horizontal: input.horizontal, jump: input.jump || jumpTicks.contains(tick))
            maxUnitsPerPhase = max(maxUnitsPerPhase, run.world.simulation.phasedDiagnostics.unitsPerPhase.max() ?? 0)
            XCTAssertTrue(run.snapshot.chunks.fullKeys.isSubset(of: run.residentChunks),
                          "workers \(workers), tick \(tick): a published chunk is not resident")
        }
        return (run, painted, maxUnitsPerPhase)
    }

    func testTwoRunsMatchFinalState() throws {
        let first = try Self.scriptedRun()
        let second = try Self.scriptedRun()
        XCTAssertEqual(first.painted, 20)
        XCTAssertEqual(first.run.currentTick, UInt64(Self.ticks))
        XCTAssertEqual(first.run.snapshot.digest, second.run.snapshot.digest)
        XCTAssertEqual(first.run.character, second.run.character)
        XCTAssertEqual(first.run.residentChunks, second.run.residentChunks)
        XCTAssertEqual(first.run.world.store, second.run.world.store)
        XCTAssertEqual(first.run.focus, second.run.focus)
        for workers in phasedReplayWorkerCounts {
            let other = try workers == 1 ? first : Self.scriptedRun(workers: workers)
            XCTAssertEqual(other.run.workerCount, workers)
            XCTAssertEqual(other.run.world.simulation.phasedContactCapacities.count, workers)
            XCTAssertGreaterThanOrEqual(other.maxUnitsPerPhase, 2, "workers \(workers): no phase had two units")
            XCTAssertEqual(other.painted, first.painted, "workers \(workers)")
            XCTAssertEqual(other.run.snapshot.digest, first.run.snapshot.digest, "workers \(workers)")
            XCTAssertEqual(other.run.character, first.run.character, "workers \(workers)")
            XCTAssertEqual(other.run.world.residentChunks, first.run.world.residentChunks, "workers \(workers)")
            XCTAssertEqual(other.run.world.store, first.run.world.store, "workers \(workers)")
            XCTAssertEqual(other.run.focus, first.run.focus, "workers \(workers)")
        }

        // Generator v1, wanted/keep/simulated radii 6/8/4, install cap 4,
        // `.phased`, workers-independent, digest v20, focus clamped for a
        // 509-cell view.
        let expectedStreamedRunGolden: UInt64 = 0x94bafd378f76263e
        XCTAssertEqual(first.run.snapshot.digest, expectedStreamedRunGolden,
                       String(format: "digest 0x%016llx", first.run.snapshot.digest))
    }

    func testDifferentSeedOrInputDiffers() throws {
        let reference = try Self.scriptedRun().run
        XCTAssertNotEqual(try Self.scriptedRun(seed: Self.seed &+ 1).run.snapshot.digest, reference.snapshot.digest)
        // Keyed draws keep the stroke from reaching the chunks resident at the
        // end, so it shows in the store holding the evicted spawn room.
        XCTAssertNotEqual(try Self.scriptedRun(stroke: false).run.world.store, reference.world.store)
    }
}

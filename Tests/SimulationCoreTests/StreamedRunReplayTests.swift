import WorldTestSupport
import XCTest
import GamePresentation
@testable import SimulationCore

/// Deterministic replay of a streamed run: the same seed, start and inputs
/// give the same final state, whatever the worker count.
///
/// The replay key is (seed, start, input sequence, build); residency comes
/// from a fresh `StreamedRunCamera` per run, so it follows from the inputs.
/// The script starts on the spawn pad, follows `DescentController` for 400
/// ticks, paints a 20-cell sand stroke in the spawn room on tick 10 and
/// presses jump on fixed ticks. Two workers-1 runs and every count of
/// `phasedReplayWorkerCounts` must end in the same state, with creatures
/// living along the way and the same number living on every tick.
final class StreamedRunReplayTests: XCTestCase {
    /// The `StreamedRunTests` fixture seed: its spawn room has a pad.
    /// Kept for the stored digest below, which belongs to this world.
    static let seed: UInt64 = 0x5717_EA3D_0000_0011
    static let ticks = 400
    static let strokeTick = 10
    static let jumpTicks: Set<Int> = [30, 31, 90, 200, 333]

    /// The scripted run on `workers` workers, the number of stroke cells
    /// painted, and the most units any phase of any tick ran. Checks after
    /// every tick that the run published only resident chunks. `observe` sees
    /// the run after each tick.
    static func scriptedRun(seed: UInt64 = seed, stroke: Bool = true, workers: Int = 1,
                            observe: (_ tick: Int, _ run: StreamedRun) -> Void = { _, _ in }) throws
        -> (run: StreamedRun, painted: Int, maxUnitsPerPhase: Int) {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: seed, workers: workers) { camera.residency(focus: $0) }
        // The replay pins streaming while moving: a lethal guide-corridor
        // landing would freeze the character partway. Vitals are still applied
        // and digested.
        run.testSetHealth(100_000)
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
            try run.advance(horizontal: input.horizontal, jump: input.jump || jumpTicks.contains(tick)) {
                camera.residency(focus: $0)
            }
            maxUnitsPerPhase = max(maxUnitsPerPhase, run.world.simulation.phasedDiagnostics.unitsPerPhase.max() ?? 0)
            XCTAssertTrue(run.snapshot.chunks.fullKeys.isSubset(of: run.residentChunks),
                          "workers \(workers), tick \(tick): a published chunk is not resident")
            observe(tick, run)
        }
        return (run, painted, maxUnitsPerPhase)
    }

    /// The scripted run and the number of sand cells `chunk` holds after tick
    /// `tick`. Throws when the chunk is not resident then.
    private static func scriptedRun(stroke: Bool, countingSandIn chunk: ChunkPosition, atTick tick: Int) throws
        -> (run: StreamedRun, sand: Int) {
        let side = SimulationGrid.chunkSize
        var sand: Int?
        let run = try scriptedRun(stroke: stroke) { currentTick, run in
            guard currentTick == tick, run.residentChunks.contains(chunk) else { return }
            sand = (0..<side * side).count { index in
                let cell = CellPosition(x: chunk.x * side + index % side, y: chunk.y * side + index / side)
                return run.world.simulation.material(at: cell) == .sand
            }
        }.run
        return (run, try XCTUnwrap(sand, "chunk \(chunk) is not resident at tick \(tick)"))
    }

    func testTwoRunsMatchFinalState() throws {
        var firstLiveCreatures: [Int] = []
        let first = try Self.scriptedRun { _, run in
            firstLiveCreatures.append(run.creatures.count(where: \.alive))
        }
        let second = try Self.scriptedRun()
        XCTAssertGreaterThan(firstLiveCreatures.max() ?? 0, 0, "creatures live during the script")
        XCTAssertEqual(first.painted, 20)
        XCTAssertEqual(first.run.currentTick, UInt64(Self.ticks))
        XCTAssertEqual(first.run.vitals.outcome, .playing)
        XCTAssertEqual(first.run.vitals, second.run.vitals)
        XCTAssertEqual(first.run.stateDigest, second.run.stateDigest)
        XCTAssertEqual(first.run.snapshot.digest, second.run.snapshot.digest)
        XCTAssertEqual(first.run.character, second.run.character)
        XCTAssertEqual(first.run.residentChunks, second.run.residentChunks)
        XCTAssertEqual(first.run.world.store, second.run.world.store)
        XCTAssertEqual(first.run.focus, second.run.focus)
        for workers in phasedReplayWorkerCounts {
            var liveCreatures = workers == 1 ? firstLiveCreatures : []
            let other = try workers == 1 ? first : Self.scriptedRun(workers: workers) { _, run in
                liveCreatures.append(run.creatures.count(where: \.alive))
            }
            XCTAssertEqual(liveCreatures, firstLiveCreatures, "workers \(workers): live creatures per tick")
            XCTAssertEqual(other.run.workerCount, workers)
            XCTAssertEqual(other.run.world.simulation.phasedContactCapacities.count, workers)
            XCTAssertGreaterThanOrEqual(other.maxUnitsPerPhase, 2, "workers \(workers): no phase had two units")
            XCTAssertEqual(other.painted, first.painted, "workers \(workers)")
            XCTAssertEqual(other.run.stateDigest, first.run.stateDigest, "workers \(workers)")
            XCTAssertEqual(other.run.vitals, first.run.vitals, "workers \(workers)")
            XCTAssertEqual(other.run.character, first.run.character, "workers \(workers)")
            XCTAssertEqual(other.run.world.residentChunks, first.run.world.residentChunks, "workers \(workers)")
            XCTAssertEqual(other.run.world.store, first.run.world.store, "workers \(workers)")
            XCTAssertEqual(other.run.focus, first.run.focus, "workers \(workers)")
        }

        // State digest (snapshot + health + outcome + used sanctuaries +
        // creature population + debris state), 100,000 HP script; terrain
        // version 4, load/keep gaps 4/5, priority cap 8, simulated radius 4,
        // `.phased`, workers-independent, digest v23,
        // focus clamped for a 427 × 427 view through `StreamedRunCamera`
        // (FixtureViewport + ViewportTracker bands).
        let expectedStreamedRunGolden: UInt64 = 0x900c0a471cdf41dd
        XCTAssertEqual(first.run.stateDigest, expectedStreamedRunGolden,
                       String(format: "state digest 0x%016llx", first.run.stateDigest))
    }

    /// Two runs of one seed stay equal with each band's creatures alive.
    func testEveryBandReplaysWithItsCreatures() throws {
        func bandRun(_ band: Int) throws -> (run: StreamedRun, mostAlive: Int, digests: [UInt64]) {
            var camera = StreamedRunCamera()
            var run = try StreamedRun(seed: Self.seed, start: .gallery(band: band)) {
                camera.residency(focus: $0)
            }
            run.testSetHealth(100_000)
            var mostAlive = 0
            var digests: [UInt64] = []
            for tick in 1...60 {
                try run.advance(horizontal: tick <= 30 ? 1 : -1, jump: tick % 20 == 0) {
                    camera.residency(focus: $0)
                }
                mostAlive = max(mostAlive, run.creatures.count(where: \.alive))
                if tick % 20 == 0 { digests.append(run.stateDigest) }
            }
            return (run, mostAlive, digests)
        }
        for band in 0...7 {
            let first = try bandRun(band)
            let second = try bandRun(band)
            XCTAssertGreaterThan(first.mostAlive, 0, "no live creature in band \(band)")
            XCTAssertEqual(first.digests, second.digests, "band \(band)")
            XCTAssertEqual(first.run.snapshot.digest, second.run.snapshot.digest, "band \(band)")
            XCTAssertEqual(first.run.creatures, second.run.creatures, "band \(band)")
        }
    }

    func testDifferentSeedOrInputDiffers() throws {
        // The stroke's sand falls from the chunk it is painted in into the
        // spawn pad's chunk below, which is still resident at tick 100.
        let spawn = try StreamedRun.startPosition(.spawnPad, generator: StreamedWorldGenerator(seed: Self.seed))
        let padChunk = ChunkPosition(cell: CellPosition(x: spawn.x, y: spawn.y - 1))
        let reference = try Self.scriptedRun(stroke: true, countingSandIn: padChunk, atTick: 100)
        let unpainted = try Self.scriptedRun(stroke: false, countingSandIn: padChunk, atTick: 100)
        XCTAssertNotEqual(try Self.scriptedRun(seed: Self.seed &+ 1).run.snapshot.digest,
                          reference.run.snapshot.digest)
        XCTAssertGreaterThan(reference.sand, unpainted.sand)
        // Keyed draws keep the stroke from reaching the chunks resident at the
        // end. The store shows that the painted spawn room chunk was flagged
        // and stored. The sand itself falls into an unflagged chunk and is
        // dropped on eviction (docs/interfaces/world-streaming.md, "Modified
        // chunks").
        XCTAssertNotEqual(unpainted.run.world.store, reference.run.world.store)
    }
}

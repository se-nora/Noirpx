import XCTest
@testable import SimulationCore

/// Deterministic replay of a streamed world: the same seed, install budget and
/// call sequence give the same state every tick, whatever the worker count.
///
/// The replay key is (seed, install budget, call sequence, build). Results are
/// not invariant across install budgets or recenter timing: residency decides
/// what is simulated, but they are invariant across worker counts. This
/// default-tier test compares tick, random state, the dirty and removed sets
/// and the step report every tick, and the full snapshot and digest every
/// 16th tick and at the end, for two workers-1 runs and for every count of
/// `phasedReplayWorkerCounts`; the slow tier (`StreamedWorldSlowTests`)
/// compares the digest every tick.
final class StreamedWorldReplayTests: XCTestCase {
    /// Kept for the stored digest below, which belongs to this world.
    static let seed: UInt64 = 0x5717_EA3D_0000_0042
    static let start = CellPosition(x: 2_024, y: -4_072)

    /// One tick's comparable state.
    struct TickRecord: Equatable {
        let tick: UInt64
        let randomState: UInt64
        let dirty: Set<ChunkPosition>
        let removed: Set<ChunkPosition>
        let report: StreamedWorld.StepReport
        /// Full snapshot and digest, on every 16th tick and the last.
        let snapshot: SimulationSnapshot?
        let digest: UInt64?
    }

    /// Runs the script on `workers` workers and calls `observe` after every
    /// tick (and after the steps that do not tick, with the report of that
    /// step).
    static func runScript(seed: UInt64 = seed, workers: Int = 1,
                          observe: (_ index: Int, _ world: StreamedWorld, _ report: StreamedWorld.StepReport) -> Void)
        throws -> StreamedWorld {
        var world = try StreamedWorld(seed: seed, workers: workers)
        var index = 0
        func step(_ report: StreamedWorld.StepReport, _ world: StreamedWorld) {
            observe(index, world, report)
            index += 1
        }
        step(try world.recenter(on: start), world)
        step(try world.advance(focus: start), world)
        // Tick 2: a sand stroke across the gx 3/4 boundary (chunks (31, -64) and (32, -64)).
        for x in 2_028...2_068 {
            try world.enqueue(SimulationCommand(tick: world.currentTick + 1, position: CellPosition(x: x, y: -4_060),
                                                material: .sand))
        }
        step(try world.advance(focus: start), world)
        var focus = start
        for _ in 0..<132 {
            focus = CellPosition(x: focus.x + 8, y: focus.y - 8)
            step(try world.advance(focus: focus), world)
        }
        // Back to the start: the stroke's chunks return from the store.
        step(try world.recenter(on: start), world)
        for _ in 0..<16 {
            step(try world.advance(focus: start), world)
        }
        return world
    }

    static let lastIndex = 1 + 1 + 1 + 132 + 1 + 16 - 1

    /// The script's records on `workers` workers. Also checks that the run
    /// published only resident chunks after every step, ran on `workers`
    /// workers and had at least one phase with two or more units.
    private func records(seed: UInt64 = seed, workers: Int) throws -> [TickRecord] {
        var records: [TickRecord] = []
        var maxUnitsPerPhase = 0
        let world = try Self.runScript(seed: seed, workers: workers) { index, world, report in
            let full = index % 16 == 0 || index == Self.lastIndex
            let snapshot = full ? world.snapshot : nil
            records.append(TickRecord(tick: world.currentTick, randomState: world.simulation.currentRandomState,
                                      dirty: world.simulation.currentDirtyChunks,
                                      removed: world.simulation.currentRemovedChunks, report: report,
                                      snapshot: snapshot, digest: snapshot?.digest))
            maxUnitsPerPhase = max(maxUnitsPerPhase, world.simulation.phasedDiagnostics.unitsPerPhase.max() ?? 0)
            XCTAssertTrue(world.snapshot.chunks.fullKeys.isSubset(of: world.residentChunks),
                          "workers \(workers), index \(index): a published chunk is not resident")
        }
        XCTAssertEqual(world.workerCount, workers)
        XCTAssertEqual(world.simulation.phasedContactCapacities.count, workers)
        XCTAssertGreaterThanOrEqual(maxUnitsPerPhase, 2, "workers \(workers): no phase had two units")
        return records
    }

    func testTwoRunsMatchEveryTick() throws {
        let first = try records(workers: 1)
        let second = try records(workers: 1)
        XCTAssertEqual(first.count, Self.lastIndex + 1)
        XCTAssertEqual(first.count, second.count)
        for (a, b) in zip(first, second) where a != b {
            XCTFail("runs diverge at tick \(a.tick)")
            break
        }
        for workers in phasedReplayWorkerCounts where workers != 1 {
            let other = try records(workers: workers)
            XCTAssertEqual(other.count, first.count, "workers \(workers)")
            for (a, b) in zip(first, other) where a != b {
                XCTFail("workers \(workers) diverge from workers 1 at tick \(a.tick)")
                break
            }
        }

        // Script properties: boundary crossings, evictions and a store reload.
        var focus = Self.start
        var verticalCrossings = 0
        var horizontalCrossings = 0
        for _ in 0..<132 {
            let next = CellPosition(x: focus.x + 8, y: focus.y - 8)
            if next.x >> 9 != focus.x >> 9 { verticalCrossings += 1 }
            if next.y >> 9 != focus.y >> 9 { horizontalCrossings += 1 }
            focus = next
        }
        XCTAssertGreaterThanOrEqual(verticalCrossings, 3)
        XCTAssertGreaterThanOrEqual(horizontalCrossings, 3)
        XCTAssertGreaterThanOrEqual(first.reduce(0) { $0 + $1.report.evicted.count }, 2)
        let stroke: Set<ChunkPosition> = [ChunkPosition(x: 31, y: -64), ChunkPosition(x: 32, y: -64)]
        XCTAssertTrue(stroke.isSubset(of: Set(first.flatMap(\.report.stored))), "the stroke's chunks are stored")
        XCTAssertTrue(stroke.isSubset(of: Set(first.flatMap(\.report.installedFromStore))),
                      "the stroke's chunks reload from the store")

        // Terrain version 8, wanted/keep/simulated radii 6/8/4, install cap 4,
        // `.phased`, workers-independent, digest v24.
        let expectedStreamedGolden: UInt64 = 0xe6c113b613d40381
        XCTAssertEqual(first.last?.digest, expectedStreamedGolden)
    }

    func testDifferentSeedChangesDigest() throws {
        func digestAfterTwoTicks(_ seed: UInt64) throws -> UInt64 {
            var world = try StreamedWorld(seed: seed)
            _ = try world.recenter(on: Self.start)
            _ = try world.advance(focus: Self.start)
            _ = try world.advance(focus: Self.start)
            return world.snapshot.digest
        }
        XCTAssertNotEqual(try digestAfterTwoTicks(Self.seed), try digestAfterTwoTicks(Self.seed &+ 1))
        XCTAssertEqual(try digestAfterTwoTicks(Self.seed), try digestAfterTwoTicks(Self.seed))
    }
}

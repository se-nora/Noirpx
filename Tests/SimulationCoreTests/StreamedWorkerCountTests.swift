import GamePresentation
import WorldTestSupport
import XCTest
@testable import SimulationCore

/// The worker count of the streamed world's phased material pass: accepted
/// range, the order of the init checks, and that material-pass writes stay
/// outside the external-write flag on several workers.
final class StreamedWorkerCountTests: XCTestCase {
    /// A spawn-pad run on `workers` workers with a fresh camera's residency.
    private func run(workers: Int) throws -> StreamedRun {
        var camera = StreamedRunCamera()
        return try StreamedRun(seed: DailyWorld.seed, workers: workers) { camera.residency(focus: $0) }
    }

    func testWorldAndRunReportTheirWorkerCount() throws {
        for workers in [1, 2, 4] {
            XCTAssertEqual(try StreamedWorld(seed: DailyWorld.seed, workers: workers).workerCount, workers)
            XCTAssertEqual(try run(workers: workers).workerCount, workers)
        }
    }

    func testDefaultWorkerCountIsOne() throws {
        var camera = StreamedRunCamera()
        XCTAssertEqual(try StreamedWorld(seed: DailyWorld.seed).workerCount, 1)
        XCTAssertEqual(try StreamedRun(seed: DailyWorld.seed) { camera.residency(focus: $0) }.workerCount, 1)
    }

    func testOutOfRangeWorkerCountThrowsInvalidWorkerCount() {
        for workers in [0, SimulationSchedule.maximumWorkerCount + 1] {
            XCTAssertThrowsError(try StreamedWorld(seed: DailyWorld.seed, workers: workers)) { error in
                guard case .invalidWorkerCount(let count)? = error as? SimulationError else {
                    return XCTFail("StreamedWorld, workers \(workers): unexpected error \(error)")
                }
                XCTAssertEqual(count, workers)
            }
            XCTAssertThrowsError(try run(workers: workers)) { error in
                guard case .invalidWorkerCount(let count)? = error as? SimulationError else {
                    return XCTFail("StreamedRun, workers \(workers): unexpected error \(error)")
                }
                XCTAssertEqual(count, workers)
            }
        }
    }

    func testInstallBudgetIsCheckedBeforeWorkerCount() {
        XCTAssertThrowsError(try StreamedWorld(seed: DailyWorld.seed, installBudgetPerTick: 0, workers: 0)) { error in
            guard case .invalidInstallBudget(let budget)? = error as? StreamedWorldError else {
                return XCTFail("unexpected error \(error)")
            }
            XCTAssertEqual(budget, 0)
        }
    }

    /// The first 64 ticks of the `StreamedWorldReplayTests` script on two
    /// workers: only the chunks of the sand stroke are flagged, whether still
    /// resident or moved to the store.
    func testMaterialPassWritesDoNotFlagChunksOnTwoWorkers() throws {
        let start = StreamedWorldReplayTests.start
        var world = try StreamedWorld(seed: StreamedWorldReplayTests.seed, workers: 2)
        var maxUnitsPerPhase = 0
        _ = try world.recenter(on: start)
        _ = try world.advance(focus: start)
        for x in 2_028...2_068 {
            try world.enqueue(SimulationCommand(tick: world.currentTick + 1, position: CellPosition(x: x, y: -4_060),
                                                material: .sand))
        }
        var focus = start
        while world.currentTick < 64 {
            if world.currentTick > 1 {
                focus = CellPosition(x: focus.x + 8, y: focus.y - 8)
            }
            _ = try world.advance(focus: focus)
            maxUnitsPerPhase = max(maxUnitsPerPhase, world.simulation.phasedDiagnostics.unitsPerPhase.max() ?? 0)
        }
        XCTAssertEqual(world.workerCount, 2)
        XCTAssertGreaterThanOrEqual(maxUnitsPerPhase, 2, "the material pass ran phases with several units")

        let stroke: Set<ChunkPosition> = [ChunkPosition(x: 31, y: -64), ChunkPosition(x: 32, y: -64)]
        let flaggedResident = Set(world.residentChunks.filter { world.simulation.isExternallyModified($0) })
        let stored = Set(world.store.chunks.keys)
        XCTAssertEqual(flaggedResident.union(stored), stroke)
    }
}

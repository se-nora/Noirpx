import XCTest
@testable import SimulationCore

/// Deterministic replay of a priority-driven streamed world: the same seed and
/// the same sequence of (call, focus, visible, priorities) and commands give
/// the same state every tick.
///
/// The replay key is (seed, camera input sequence, commands, build), not only
/// the seed: the viewport decides what is resident. The camera input comes
/// from `GamePresentation`'s `FixtureViewport` and `ViewportTracker` through
/// `PriorityCameraFixture`, so tracker band drift changes the golden
/// (`StreamedWorldPriorityTests.testTrackerBandsMatchPriorityGaps` pins the
/// bands). Results are invariant across worker counts. This default-tier test
/// compares tick, random state, the resident, dirty and removed sets and the
/// step report every tick, and the full snapshot and digest every 16th tick
/// and at the end, for two workers-1 runs and for every count of
/// `phasedReplayWorkerCounts`; the slow tier
/// (`StreamedWorldPrioritySlowTests`) compares the digest every tick.
final class StreamedWorldPriorityReplayTests: XCTestCase {
    /// Kept for the stored digest below, which belongs to this world.
    static let seed: UInt64 = 0x5717_EA3D_0000_0052
    static let startY = -2_048
    static let descentTicks = 160
    static let panTicks = 96

    /// One tick's comparable state.
    struct TickRecord: Equatable {
        let tick: UInt64
        let randomState: UInt64
        let resident: Set<ChunkPosition>
        let dirty: Set<ChunkPosition>
        let removed: Set<ChunkPosition>
        let report: StreamedWorld.StepReport
        /// Full snapshot and digest, on every 16th tick and the last.
        let snapshot: SimulationSnapshot?
        let digest: UInt64?
    }

    /// The cells of the sand stroke enqueued after index 1.
    static func strokeCells(_ start: CellPosition) -> [CellPosition] {
        ((start.x - 10)...(start.x + 10)).map { CellPosition(x: $0, y: start.y + 40) }
    }

    static func start(_ world: StreamedWorld) -> CellPosition {
        CellPosition(x: world.generator.corridorCenterX(atY: startY), y: startY)
    }

    /// Runs the script on `workers` workers with a fresh camera fixture for
    /// `view` and calls `observe` after every step (and after the recenter,
    /// which does not tick, with its report).
    static func runScript(seed: UInt64 = seed, view: PriorityView = .landscape, workers: Int = 1,
                          observe: (_ index: Int, _ world: StreamedWorld, _ report: StreamedWorld.StepReport) -> Void)
        throws -> StreamedWorld {
        var camera = PriorityCameraFixture(view)
        var world = try StreamedWorld(seed: seed, workers: workers)
        let generator = world.generator
        let start = start(world)
        var index = 0
        func step(_ report: StreamedWorld.StepReport, _ world: StreamedWorld) {
            observe(index, world, report)
            index += 1
        }
        step(try world.recenter(on: start, try camera.input(start)), world)
        step(try world.advance(focus: start, try camera.input(start)), world)
        for cell in strokeCells(start) {
            try world.enqueue(SimulationCommand(tick: world.currentTick + 1, position: cell, material: .sand))
        }
        step(try world.advance(focus: start, try camera.input(start)), world)
        var focus = start
        for _ in 0..<descentTicks {
            focus = PriorityTestSupport.descentStep(from: focus, generator: generator)
            step(try world.advance(focus: focus, try camera.input(focus)), world)
        }
        // Pan right, then back: chunks evicted on the way out regenerate.
        for dx in [StreamedWorld.maxFocusStepPerTick, -StreamedWorld.maxFocusStepPerTick] {
            for _ in 0..<panTicks {
                focus = CellPosition(x: focus.x + dx, y: focus.y)
                step(try world.advance(focus: focus, try camera.input(focus)), world)
            }
        }
        return world
    }

    static let lastIndex = 1 + 1 + 1 + descentTicks + panTicks + panTicks - 1

    /// The script's records on `workers` workers. Also checks that the run
    /// published only resident chunks after every step, ran on `workers`
    /// workers and had at least one phase with two or more units.
    static func records(seed: UInt64 = seed, workers: Int) throws -> [TickRecord] {
        var records: [TickRecord] = []
        var maxUnitsPerPhase = 0
        let world = try runScript(seed: seed, workers: workers) { index, world, report in
            let full = index % 16 == 0 || index == lastIndex
            let snapshot = full ? world.snapshot : nil
            records.append(TickRecord(tick: world.currentTick, randomState: world.simulation.currentRandomState,
                                      resident: world.residentChunks, dirty: world.simulation.currentDirtyChunks,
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

    func testPriorityTwoRunsMatchEveryTick() throws {
        let first = try Self.records(workers: 1)
        let second = try Self.records(workers: 1)
        XCTAssertEqual(first.count, Self.lastIndex + 1)
        XCTAssertEqual(first.count, second.count)
        for (index, (a, b)) in zip(first, second).enumerated() where a != b {
            XCTFail("runs diverge at index \(index), tick \(a.tick)")
            break
        }
        for workers in phasedReplayWorkerCounts where workers != 1 {
            let other = try Self.records(workers: workers)
            XCTAssertEqual(other.count, first.count, "workers \(workers)")
            for (index, (a, b)) in zip(first, other).enumerated() where a != b {
                XCTFail("workers \(workers) diverge from workers 1 at index \(index), tick \(a.tick)")
                break
            }
        }

        // Script properties: evictions, the stroke's chunks stored, installs
        // on the pan back.
        XCTAssertGreaterThan(first.reduce(0) { $0 + $1.report.evicted.count }, 0)
        let start = Self.start(try StreamedWorld(seed: Self.seed))
        let stroke = Set(Self.strokeCells(start).map { ChunkPosition(cell: $0) })
        XCTAssertTrue(stroke.isSubset(of: Set(first.flatMap(\.report.stored))), "the stroke's chunks are stored")
        let panBack = first[(Self.lastIndex + 1 - Self.panTicks)...]
        XCTAssertGreaterThan(panBack.reduce(0) { $0 + $1.report.installed.count }, 0, "the pan back installs")

        // Terrain version 8, load/keep gaps 4/5, priority cap 8, simulated radius
        // 4, view 427 × 240 through FixtureViewport + ViewportTracker,
        // `.phased`, workers-independent, digest v24.
        let expectedPriorityGolden: UInt64 = 0x1c31fd5caae099bf
        XCTAssertEqual(first.last?.digest, expectedPriorityGolden)
    }

    func testPriorityResultsDependOnViewportNotOnlySeed() throws {
        // At y = -3_070 the 240- and 267-row views end in different chunk rows.
        let y = -3_070
        func recentered(_ view: PriorityView) throws -> (visible: ChunkRegion, resident: Set<ChunkPosition>) {
            var camera = PriorityCameraFixture(view)
            var world = try StreamedWorld(seed: Self.seed)
            let focus = CellPosition(x: world.generator.corridorCenterX(atY: y), y: y)
            let input = try camera.input(focus)
            _ = try world.recenter(on: focus, input)
            return (input.visible, world.residentChunks)
        }
        let landscape = try recentered(.landscape)
        let tall = try recentered(.tall)
        XCTAssertNotEqual(landscape.visible, tall.visible)
        XCTAssertNotEqual(landscape.resident, tall.resident)
    }
}

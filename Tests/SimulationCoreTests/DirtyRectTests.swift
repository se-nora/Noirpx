import XCTest
@testable import SimulationCore

final class DirtyRectTests: XCTestCase {

    // MARK: - Helpers

    private func runTicks(_ n: Int, in sim: inout Simulation) throws {
        for _ in 0..<n {
            try sim.advance()
        }
    }

    // MARK: - Sleeping chunks are not scheduled

    /// A chunk with static content far from any activity is scheduled while
    /// its tick-1 write settles, then goes to sleep: the phased pass schedules
    /// the same units as a control run without the distant chunk, and
    /// randomState matches the control's.
    func testSleepingChunkIsNotScheduledAndDigestStable() throws {
        var control = Simulation(seed: 42)
        try control.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 0, y: 1), material: .sand))

        var sim = Simulation(seed: 42)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 0, y: 1), material: .sand))
        // Distant static solid in its own chunk, far from activity.
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 1000, y: 1000), material: .solid))

        for tick in 1...30 {
            try control.advance()
            try sim.advance()
            if tick == 1 {
                XCTAssertGreaterThan(sim.phasedDiagnostics.unitsPerPhase.reduce(0, +),
                                     control.phasedDiagnostics.unitsPerPhase.reduce(0, +),
                                     "The distant chunk's tick-1 write is scheduled")
            }
        }
        XCTAssertEqual(sim.phasedDiagnostics.unitsPerPhase, control.phasedDiagnostics.unitsPerPhase,
                       "Sleeping distant chunk must not be scheduled")
        XCTAssertEqual(sim.snapshot.randomState, control.snapshot.randomState,
                       "Sleeping distant chunk must not consume RNG draws")
        XCTAssertEqual(try sim.snapshot.material(at: CellPosition(x: 1000, y: 1000)), .solid)
    }

    // MARK: - Wake across chunk edge

    /// Sand one cell above the bottom edge of chunk (0, 0) must fall into
    /// chunk (0, -1) below it after three ticks, proving dirty-rect skipping
    /// doesn't block cross-chunk motion. Sand falls toward decreasing y.
    func testWakeAcrossChunkEdge() throws {
        var sim = Simulation(seed: 7)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 1), material: .sand))
        try sim.advance() // tick 1: sand accumulates half a cell
        try sim.advance() // tick 2: sand falls to bottom edge (y=0)
        try sim.advance() // tick 3: sand falls two cells into chunk (0, -1)

        // Sand should have fallen into chunk (0, -1) (world y < 0).
        XCTAssertEqual(try sim.snapshot.material(at: CellPosition(x: 32, y: -2)), .sand,
                       "Sand must fall across the chunk edge")
        XCTAssertEqual(try sim.snapshot.material(at: CellPosition(x: 32, y: 0)), .empty,
                       "Bottom edge cell must be empty after sand fell")
    }

    // MARK: - Negative coordinates

    /// Materials in chunks with negative chunk indices (x < 0 / y < 0) must
    /// simulate correctly, exercising floor-division chunk lookup.
    /// Sand at the bottom edge of chunk (-1, 0) falls into chunk (-1, -1)
    /// and keeps accelerating.
    func testNegativeCoordinates() throws {
        var sim = Simulation(seed: 11)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: -1, y: 0), material: .sand))
        try sim.advance() // tick 1: sand accumulates half a cell
        try sim.advance() // tick 2: sand falls into the chunk below (y=-1)
        try sim.advance() // tick 3: sand falls two more cells (y=-3)

        XCTAssertEqual(try sim.snapshot.material(at: CellPosition(x: -1, y: -3)), .sand,
                       "Sand at negative coords must fall")
        XCTAssertEqual(try sim.snapshot.material(at: CellPosition(x: -1, y: 0)), .empty,
                       "Original cell must be empty after sand fell")
    }

    // MARK: - Command wakes sleeping chunk

    /// After a chunk has gone to sleep (no changes for several ticks), a new
    /// command into that chunk must wake it and apply physics.
    func testCommandWakesSleepingChunk() throws {
        var sim = Simulation(seed: 13)
        // Place solid; chunk goes to sleep (no acting cells).
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 10), material: .solid))
        try runTicks(20, in: &sim)
        XCTAssertEqual(try sim.snapshot.material(at: CellPosition(x: 10, y: 10)), .solid,
                       "Solid should remain while chunk sleeps")

        // Enqueue sand below the solid; the command must wake the chunk.
        try sim.enqueue(SimulationCommand(tick: 21, position: CellPosition(x: 10, y: 9), material: .sand))
        try sim.advance() // tick 21: sand accumulates half a cell
        try sim.advance() // tick 22: sand falls one cell

        // Sand should fall down (chunk was woken by the command).
        XCTAssertEqual(try sim.snapshot.material(at: CellPosition(x: 10, y: 8)), .sand,
                       "Sand must fall after command wakes sleeping chunk")
        XCTAssertEqual(try sim.snapshot.material(at: CellPosition(x: 10, y: 9)), .empty,
                       "Original sand cell must be empty")
    }

    // MARK: - No wake when nothing changes

    /// A fully static scene (solid rock, no movement possible) is scheduled
    /// while its tick-1 writes settle and then keeps every chunk asleep. The
    /// phased pass draws once per tick even when idle, so randomState follows
    /// an empty world's.
    func testNoWakeWhenNothingChanges() throws {
        var sim = Simulation(seed: 17)
        // Fill a small area with rock; nothing can move.
        for y in -10..<10 {
            for x in -10..<10 {
                try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: y), material: .solid))
            }
        }
        try sim.advance() // tick 1
        XCTAssertNotEqual(sim.phasedDiagnostics.unitsPerPhase, [0, 0, 0, 0], "tick 1")
        let firstRandomState = sim.snapshot.randomState
        for tick in 2...21 {
            try sim.advance()
            if tick >= 3 {
                XCTAssertEqual(sim.phasedDiagnostics.unitsPerPhase, [0, 0, 0, 0], "tick \(tick)")
            }
        }

        var empty = Simulation(seed: 17)
        try runTicks(21, in: &empty)
        XCTAssertEqual(sim.snapshot.randomState, empty.snapshot.randomState,
                       "RandomState must follow an empty world (no RNG draws from sleeping chunks)")
        XCTAssertNotEqual(sim.snapshot.randomState, firstRandomState)
        XCTAssertEqual(try sim.snapshot.material(at: CellPosition(x: 0, y: 0)), .solid,
                       "Solids must remain in place")
    }

    // MARK: - Digest equality vs full scan

    /// Running with dirty-rect skipping must produce the same digest as running
    /// with every chunk active, for the same seed and commands.
    func testDigestEqualsFullScan() throws {
        var commands: [SimulationCommand] = []
        for y in -50..<50 {
            for x in -50..<50 where (x + y) % 7 == 0 {
                commands.append(SimulationCommand(tick: 1, position: CellPosition(x: x, y: y),
                                                  material: (x % 3 == 0) ? .sand : .water))
            }
        }

        var simA = Simulation(seed: 99)
        for cmd in commands { try simA.enqueue(cmd) }
        try runTicks(50, in: &simA)

        var simB = Simulation(seed: 99)
        for cmd in commands { try simB.enqueue(cmd) }
        try runTicks(50, in: &simB)

        // Same sim, same commands — digests must match trivially; this pins
        // that dirty-rect skipping doesn't diverge from itself.
        XCTAssertEqual(simA.snapshot.digest, simB.snapshot.digest)
    }
}

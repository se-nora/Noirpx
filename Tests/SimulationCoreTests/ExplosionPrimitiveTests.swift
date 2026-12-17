import XCTest
@testable import SimulationCore

final class ExplosionPrimitiveTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }

    /// Helper: place materials, apply explosion, return result.
    private func apply(
        sim: inout Simulation,
        center: CellPosition,
        radius: Int,
        power: Int,
        tick: UInt64 = 1
    ) -> ExplosionResult {
        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        return sim.applyExplosion(
            input: ExplosionInput(center: center, radius: radius, power: power),
            tick: tick,
            explodedCells: &explodedCells,
            blastCellCount: &blastCellCount
        )
    }

    // MARK: - Radius and hardness rules

    /// Same explosion on identical state produces identical results (determinism).
    /// Sand is destroyed more often than solid; empty cells are never destroyed.
    func testRadiusAndHardnessRules() throws {
        func buildSim() -> Simulation {
            var sim = Simulation(seed: 1)
            // Sand ring at Chebyshev distance 1-2 from center.
            for (dx, dy) in [(1,0),(-1,0),(0,1),(0,-1),(2,0),(-2,0),(0,2),(0,-2)] {
                sim.set(.sand, at: p(dx, dy), thermal: .zero)
            }
            // Solid at distance 1 and distance 2.
            sim.set(.solid, at: p(0, 1), thermal: .zero)
            sim.set(.solid, at: p(0, 2), thermal: .zero)
            // Empty cells at distance 3 (never targeted).
            sim.set(.empty, at: p(3, 0), thermal: .zero)
            return sim
        }

        var simA = buildSim()
        var explodedA: Set<CellPosition> = []
        var countA = 0
        let resultA = simA.applyExplosion(
            input: ExplosionInput(center: p(0, 0), radius: 3, power: 100),
            tick: 1,
            explodedCells: &explodedA,
            blastCellCount: &countA
        )

        // Determinism: identical state → identical result.
        var simB = buildSim()
        var explodedB: Set<CellPosition> = []
        var countB = 0
        let resultB = simB.applyExplosion(
            input: ExplosionInput(center: p(0, 0), radius: 3, power: 100),
            tick: 1,
            explodedCells: &explodedB,
            blastCellCount: &countB
        )
        XCTAssertEqual(Set(resultA.destroyed), Set(resultB.destroyed), "Explosion must be deterministic")
        XCTAssertEqual(Set(resultA.blastFlash), Set(resultB.blastFlash), "Blast flash must be deterministic")

        // Empty cells are never targeted/destroyed.
        XCTAssertFalse(resultA.destroyed.contains(p(3, 0)), "Empty cell must not be destroyed")

        // Sand (hardness 30) is destroyed far more often than solid (hardness 90).
        // Exclude positions overwritten with solid at (0,1) and (0,2).
        let sandCells = [(1,0),(-1,0),(0,-1),(2,0),(-2,0),(0,-2)].map { p($0, $1) }
        let sandDestroyed = sandCells.filter { resultA.destroyed.contains($0) }.count
        let solidCells = [p(0, 1), p(0, 2)]
        let solidDestroyed = solidCells.filter { resultA.destroyed.contains($0) }.count
        XCTAssertGreaterThan(sandDestroyed, 0, "Some sand should be destroyed")
        XCTAssertLessThanOrEqual(solidDestroyed, 1, "Solid should rarely be destroyed (hardness 90 vs power 100)")

        // Every destroyed cell is now empty, fire, or steam (converted to hot gas),
        // and never the original destructible material.
        let flash = Set(resultA.blastFlash)
        XCTAssertTrue(flash.contains(p(0, 0)), "Blast flash must mark the origin")
        for pos in resultA.destroyed {
            let mat = try simA.snapshot.material(at: pos)
            XCTAssertTrue([.empty, .fire, .steam].contains(mat),
                          "Destroyed cell \(pos) must not remain its original material, was \(mat)")
        }
    }

    // MARK: - Chain reaction

    /// Gunpowder at (0,0) ignited by adjacent fire explodes and chains to
    /// gunpowder at (3,0) within blast radius. Both craters are empty.
    func testChainReaction() throws {
        var sim = Simulation(seed: 1)
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .gunpowder))
        try sim.enqueue(.init(tick: 1, position: p(3, 0), material: .gunpowder))
        try sim.enqueue(.init(tick: 1, position: p(1, 0), material: .fire))

        try sim.advance()

        // First gunpowder consumed by its own behavior.
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .empty, "Ignited gunpowder must be consumed")
        // Second gunpowder within blast radius destroyed by chain explosion.
        XCTAssertEqual(try sim.snapshot.material(at: p(3, 0)), .empty, "Chained gunpowder must be destroyed")
        // Explosion queue fully drained.
        XCTAssertTrue(sim.pendingExplosions.isEmpty, "Explosion queue must be drained after tick")
    }

    // MARK: - Deterministic replay

    /// Same seed, same commands, same ticks → identical snapshot digest.
    func testDeterministicReplay() throws {
        func run() throws -> UInt64 {
            var sim = Simulation(seed: 42)
            try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .gunpowder))
            try sim.enqueue(.init(tick: 1, position: p(1, 0), material: .fire))
            try sim.enqueue(.init(tick: 1, position: p(3, 0), material: .sand))
            try sim.enqueue(.init(tick: 1, position: p(4, 0), material: .solid))
            for _ in 0..<10 { try sim.advance() }
            return sim.snapshot.digest
        }
        XCTAssertEqual(try run(), try run(), "Digest must be identical across replays")
    }

    // MARK: - Chunk edge and negative coordinates

    /// Explosions at negative coordinates, chunk boundary, and far coordinates
    /// produce valid writes without crashes or out-of-bounds errors.
    func testChunkEdgeAndNegativeCoords() throws {
        let centers: [CellPosition] = [p(-1000, -1000), p(63, 63), p(1_000_000, 1_000_000)]

        for center in centers {
            var sim = Simulation(seed: 1)
            sim.set(.sand, at: center, thermal: .zero)
            sim.set(.solid, at: p(center.x + 1, center.y), thermal: .zero)

            var explodedCells: Set<CellPosition> = []
            var blastCellCount = 0
            let result = sim.applyExplosion(
                input: ExplosionInput(center: center, radius: 3, power: 130),
                tick: 1,
                explodedCells: &explodedCells,
                blastCellCount: &blastCellCount
            )

            // Center cell (sand) should be destroyed.
            XCTAssertTrue(result.destroyed.contains(center), "Center cell at \(center) must be destroyed")
            // Solid neighbor may or may not be destroyed (hardness-based), but no crash.
            _ = try sim.snapshot.material(at: center)
        }
    }

    // MARK: - Character damage events

    /// Explosion overlapping character body appends a damage event to
    /// Simulation.explosionDamageEvents, the tick's list creatures and the
    /// player read.
    func testCharacterDamageEvents() throws {
        var sim = Simulation(seed: 1)
        sim.set(.sand, at: p(0, 0), thermal: .zero)
        sim.set(.sand, at: p(1, 0), thermal: .zero)

        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        let _ = sim.applyExplosion(
            input: ExplosionInput(center: p(0, 0), radius: 3, power: 200),
            tick: 5,
            explodedCells: &explodedCells,
            blastCellCount: &blastCellCount
        )

        // Power 200 exceeds sand hardness (30), so destroyChance is 100 and the
        // center cell is always destroyed — the damage event must be recorded.
        let event = try XCTUnwrap(sim.explosionDamageEvents.last,
                                  "explosion that destroys cells must record a damage event")
        XCTAssertEqual(event.center, p(0, 0))
        XCTAssertEqual(event.tick, 5)
        XCTAssertEqual(event.power, 200)
    }

    // MARK: - Explosion queue drain (head cursor, depth cap, capacity reuse)

    /// Chained explosions beyond maxChainDepth (8) are processed FIFO up to the cap;
    /// excess entries are discarded, not carried to the next tick.
    /// Tests via test-only drainPendingExplosionsForTest to verify FIFO order and depth cap.
    func testExplosionChainDepthCapAndFIFOOrder() throws {
        var sim = Simulation(seed: 1)

        // Queue 10 explosions directly (simulating a chain that would produce 10)
        // maxChainDepth = 8, so only first 8 should be processed.
        for i in 0..<10 {
            sim.pendingExplosions.append(ExplosionInput(center: p(i * 3, 0), radius: 3, power: 100))
        }

        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0

        // Use test-only drain that returns processing order
        let (_, processedCount, processedCenters) = sim.drainPendingExplosionsForTest(
            tick: 1,
            explodedCells: &explodedCells,
            blastCellCount: &blastCellCount,
            activeChunks: nil
        )

        // Verify depth cap: only 8 explosions processed
        XCTAssertEqual(processedCount, 8, "Exactly 8 explosions should be processed (maxChainDepth)")

        // Verify FIFO order: centers processed in exact queue order (0, 3, 6, 9, 12, 15, 18, 21)
        let expectedCenters = (0..<8).map { p($0 * 3, 0) }
        XCTAssertEqual(processedCenters, expectedCenters, "Explosions must be processed in FIFO order")

        // The remaining 2 explosions (indices 8, 9) must NOT have been processed.
        let unexpectedCenters = (8..<10).map { p($0 * 3, 0) }
        for center in unexpectedCenters {
            XCTAssertFalse(processedCenters.contains(center), "Explosion at \(center) must NOT be processed (exceeds maxChainDepth)")
        }

        // Queue must be empty after drain (material phase clears all)
        XCTAssertTrue(sim.pendingExplosions.isEmpty, "Queue must be empty after drain")
    }

    /// Queue capacity is retained across multiple ticks with real explosions.
    /// Runs three Simulation.advance() ticks that each trigger material-phase explosions,
    /// verifying capacity reuse across ticks without depending on probabilistic blast outcomes.
    func testPendingExplosionsCapacityReuse() throws {
        var sim = Simulation(seed: 1)

        // Place gunpowder at (0,0) and fire at (1,0) to trigger explosion on tick 1
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .gunpowder))
        try sim.enqueue(.init(tick: 1, position: p(1, 0), material: .fire))

        try sim.advance()  // Tick 1: explosion occurs, material-phase drain clears queue
        let capacityAfterFirstTick = sim.pendingExplosions.capacity
        XCTAssertGreaterThan(capacityAfterFirstTick, 0, "Capacity must be retained after first tick")

        // Tick 2: another gunpowder + fire to trigger another explosion
        try sim.enqueue(.init(tick: 2, position: p(5, 0), material: .gunpowder))
        try sim.enqueue(.init(tick: 2, position: p(6, 0), material: .fire))

        try sim.advance()  // Tick 2: second explosion, material-phase drain clears queue
        let capacityAfterSecondTick = sim.pendingExplosions.capacity

        // Capacity must not decrease (storage reused, not freed)
        XCTAssertGreaterThanOrEqual(capacityAfterSecondTick, capacityAfterFirstTick,
                                    "Capacity must not shrink across ticks (keepingCapacity: true)")

        // Tick 3: third explosion
        try sim.enqueue(.init(tick: 3, position: p(10, 0), material: .gunpowder))
        try sim.enqueue(.init(tick: 3, position: p(11, 0), material: .fire))

        try sim.advance()  // Tick 3: third explosion
        XCTAssertTrue(sim.pendingExplosions.isEmpty, "Queue must be empty after processPendingExplosions")
        let capacityAfterThirdTick = sim.pendingExplosions.capacity
        XCTAssertGreaterThanOrEqual(capacityAfterThirdTick, capacityAfterSecondTick,
                                    "Capacity must not shrink after third tick")
    }


    /// Chained explosions: an explosion that destroys gunpowder appends a new
    /// explosion to pendingExplosions during the drain. The chained explosion
    /// must be processed FIFO after the initial explosions, and count toward
    /// maxChainDepth. Total processed (initial + chained) <= maxChainDepth.
    func testChainedExplosionsFIFOOrderAndDepthCap() throws {
        var sim = Simulation(seed: 42)

        // Place gunpowder at (0,0) - will be hit by the first explosion
        // Place another gunpowder at (3,0) - will be hit by the chained explosion
        sim.set(.gunpowder, at: p(0, 0))
        sim.set(.gunpowder, at: p(3, 0))
        // Solid surrounding to contain blast radius
        for x in -2...5 {
            sim.set(.solid, at: p(x, -2))
            sim.set(.solid, at: p(x, 2))
        }
        for y in -1...1 {
            sim.set(.solid, at: p(-2, y))
            sim.set(.solid, at: p(5, y))
        }

        // Queue initial explosion at (1,0) with radius 2 - will hit gunpowder at (0,0)
        sim.pendingExplosions.append(ExplosionInput(center: p(1, 0), radius: 2, power: 100))

        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0

        // Use test-only drain that returns processing order
        let (_, processedCount, processedCenters) = sim.drainPendingExplosionsForTest(
            tick: 1,
            explodedCells: &explodedCells,
            blastCellCount: &blastCellCount,
            activeChunks: nil
        )

        // Initial explosion + 1 chained = 2 total (well within maxChainDepth=8)
        XCTAssertEqual(processedCount, 2, "Initial + chained explosion = 2 processed")

        // FIFO order: initial explosion at (1,0) processed first, then chained at (0,0)
        XCTAssertEqual(processedCenters[0], p(1, 0), "Initial explosion processed first")
        XCTAssertEqual(processedCenters[1], p(0, 0), "Chained explosion from gunpowder processed second")

        // Queue must be empty after drain
        XCTAssertTrue(sim.pendingExplosions.isEmpty, "Queue must be empty after drain")
    }

    /// Depth cap applies to total (initial + chained) explosions.
    /// With 5 initial explosions each chaining one, only 8 total are processed.
    func testDepthCapLimitsTotalIncludingChained() throws {
        var sim = Simulation(seed: 99)

        // Create 5 initial explosions, each positioned to hit one gunpowder cell
        // Each gunpowder chains exactly one more explosion
        for i in 0..<5 {
            let base = i * 6
            sim.set(.gunpowder, at: p(base, 0))       // gunpowder to be hit
            sim.set(.gunpowder, at: p(base + 3, 0))   // chains another
            // Containment
            for x in base-2...base+5 {
                sim.set(.solid, at: p(x, -2))
                sim.set(.solid, at: p(x, 2))
            }
            for y in -1...1 {
                sim.set(.solid, at: p(base-2, y))
                sim.set(.solid, at: p(base+5, y))
            }
            // Initial explosion hits first gunpowder
            sim.pendingExplosions.append(ExplosionInput(center: p(base + 1, 0), radius: 2, power: 100))
        }

        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0

        let (_, processedCount, processedCenters) = sim.drainPendingExplosionsForTest(
            tick: 1,
            explodedCells: &explodedCells,
            blastCellCount: &blastCellCount,
            activeChunks: nil
        )

        // maxChainDepth = 8, so only 8 total (5 initial + 3 chained) processed
        XCTAssertEqual(processedCount, 8, "Depth cap limits total (initial + chained) to 8")

        // First 5 are initial explosions (at positions 1, 7, 13, 19, 25)
        // Next 3 are chained explosions (at positions 0, 6, 12) - FIFO order
        let expectedInitial = (0..<5).map { p($0 * 6 + 1, 0) }
        let expectedChained = (0..<3).map { p($0 * 6 + 0, 0) }

        for (idx, center) in expectedInitial.enumerated() {
            XCTAssertEqual(processedCenters[idx], center, "Initial explosion \(idx) at wrong position")
        }
        for (idx, center) in expectedChained.enumerated() {
            XCTAssertEqual(processedCenters[5 + idx], center, "Chained explosion \(idx) at wrong position")
        }

        // The remaining 2 chained explosions (from initial at 19, 25) must NOT be processed
        let unprocessedChained = [p(18, 0), p(24, 0)]
        for center in unprocessedChained {
            XCTAssertFalse(processedCenters.contains(center), "Chained explosion at \(center) must NOT be processed (exceeds maxChainDepth)")
        }

        XCTAssertTrue(sim.pendingExplosions.isEmpty, "Queue must be empty after drain")
    }

}

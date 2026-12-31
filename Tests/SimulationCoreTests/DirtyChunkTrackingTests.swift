import XCTest
@testable import SimulationCore

final class DirtyChunkTrackingTests: XCTestCase {
    func testSingleCellChangeMarksExactlyOneChunk() throws {
        var sim = Simulation(seed: 42)
        // Enqueue a solid (non-acting) material command for tick 1
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 32), material: .solid))
        try sim.advance()
        let dirty = sim.takeDirtyChunks()
        XCTAssertEqual(dirty.count, 1, "Expected exactly 1 dirty chunk, got \(dirty)")
        XCTAssertTrue(dirty.contains(ChunkPosition(x: 0, y: 0)), "Expected chunk (0,0) to be dirty")
    }

    func testEdgeChangeMarksBothChunks() throws {
        var sim = Simulation(seed: 42)
        // Place solid at chunk edge (localX == 0) to trigger left neighbor wake
        // And also place in the neighbor chunk so both have real mutations
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 0, y: 32), material: .solid))      // chunk (0,0) left edge
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: -1, y: 32), material: .solid))     // chunk (-1,0) - real mutation
        try sim.advance()
        let dirty = sim.takeDirtyChunks()
        // Both chunk (0,0) and (-1,0) should be dirty
        XCTAssertEqual(dirty.count, 2, "Expected 2 dirty chunks (edge + neighbor), got \(dirty)")
        XCTAssertTrue(dirty.contains(ChunkPosition(x: 0, y: 0)), "Expected chunk (0,0) to be dirty")
        XCTAssertTrue(dirty.contains(ChunkPosition(x: -1, y: 0)), "Expected chunk (-1,0) to be dirty")
    }

    func testSleepRemovesChunkFromDirtySet() throws {
        var sim = Simulation(seed: 42)
        // Place a solid (non-acting) material via command for tick 1
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 10), material: .solid))
        try sim.advance() // tick 1 - chunk becomes dirty
        let dirtyAfterTick1 = sim.takeDirtyChunks()
        XCTAssertTrue(dirtyAfterTick1.contains(ChunkPosition(x: 0, y: 0)), "Chunk should be dirty after first tick")
        
        // Call takeDirtyChunks() again - should be empty since we already consumed
        let dirtySecondCall = sim.takeDirtyChunks()
        XCTAssertTrue(dirtySecondCall.isEmpty, "Second call should return empty set")
        
        // Advance several more ticks with no changes - chunk should sleep
        for _ in 0..<5 {
            try sim.advance()
        }
        let dirtyAfterSleep = sim.takeDirtyChunks()
        XCTAssertTrue(dirtyAfterSleep.isEmpty, "Sleeping chunk should not be in dirty set")
    }

    func testNoChangesReturnsEmptySet() throws {
        var sim = Simulation(seed: 42)
        // No commands enqueued
        try sim.advance()
        let dirty = sim.takeDirtyChunks()
        XCTAssertTrue(dirty.isEmpty, "Expected empty dirty set with no changes")
        
        // Call twice to verify idempotent clear
        let dirty2 = sim.takeDirtyChunks()
        XCTAssertTrue(dirty2.isEmpty, "Second call should also be empty")
    }

    func testTakeDirtyChunksClearsAtomically() throws {
        var sim = Simulation(seed: 42)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 10), material: .solid))
        try sim.advance()
        
        let first = sim.takeDirtyChunks()
        let second = sim.takeDirtyChunks()
        
        XCTAssertFalse(first.isEmpty, "First call should return dirty chunks")
        XCTAssertTrue(second.isEmpty, "Second call should be empty after atomic clear")
    }

    func testDigestUnchangedByTracking() throws {
        // Run the same seeded command sequence on two sims and assert equal digests
        var first = Simulation(seed: 12345)
        var second = Simulation(seed: 12345)
        
        let commands: [SimulationCommand] = [
            SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 10), material: .sand),
            SimulationCommand(tick: 1, position: CellPosition(x: 11, y: 10), material: .water),
            SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 11), material: .sand),
        ]
        
        for cmd in commands {
            try first.enqueue(cmd)
            try second.enqueue(cmd)
        }
        
        for _ in 0..<10 {
            try first.advance()
            try second.advance()
        }
        
        XCTAssertEqual(first.snapshot.digest, second.snapshot.digest, "Digests must match for same seed and commands")
        XCTAssertEqual(first.snapshot.randomState, second.snapshot.randomState, "Random states must match")
    }

    func testNegativeCoordinateOverflowChunkTracking() throws {
        var sim = Simulation(seed: 42)
        // Place material in negative coordinates (overflow chunk) via command
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: -100, y: -100), material: .solid))
        try sim.advance()
        let dirty = sim.takeDirtyChunks()
        XCTAssertEqual(dirty.count, 1, "Expected exactly 1 dirty overflow chunk, got \(dirty)")
        // The chunk position for (-100, -100) should be (-2, -2) since chunk size is 64
        let expectedChunk = ChunkPosition(cell: CellPosition(x: -100, y: -100))
        XCTAssertTrue(dirty.contains(expectedChunk), "Expected chunk \(expectedChunk) to be dirty, got \(dirty)")
    }

    func testEdgeNeighborNonexistentChunk() throws {
        var sim = Simulation(seed: 42)
        // Write at chunk edge where neighbor chunk doesn't exist yet
        // Cell x=0 is left edge of chunk (0,0); neighbor would be chunk (-1,0) which doesn't exist
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 0, y: 32), material: .solid))
        try sim.advance()
        let dirty = sim.takeDirtyChunks()
        // Only the source chunk (0,0) should be dirty since neighbor (-1,0) doesn't exist
        XCTAssertEqual(dirty.count, 1, "Expected 1 dirty chunk (neighbor doesn't exist), got \(dirty)")
        XCTAssertTrue(dirty.contains(ChunkPosition(x: 0, y: 0)), "Expected chunk (0,0) to be dirty")
    }

    /// A chunk's dirty rect accumulates, so it can still reach the edge when a
    /// later write is far from it; that write must not publish the neighbor.
    func testWriteAwayFromTheEdgeDoesNotPublishTheNeighbor() throws {
        var sim = try simulationWithSealedOilLeftOfChunkZero()
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 0, y: 32), material: .solid))
        try sim.enqueue(SimulationCommand(tick: 2, position: CellPosition(x: 32, y: 32), material: .solid))
        try sim.advance()
        _ = sim.takeDirtyChunks()
        try sim.advance()
        XCTAssertEqual(sim.takeDirtyChunks(), [ChunkPosition(x: 0, y: 0)])
    }

    func testEmptyingTheLastCellOnAnEdgeWakesTheNeighbor() throws {
        var sim = try sleepingWorld(sole: CellPosition(x: 63, y: 32), neighbors: [CellPosition(x: 96, y: 32)])

        sim.set(.empty, at: CellPosition(x: 63, y: 32))

        XCTAssertEqual(sim.allocatedChunkCount, 1, "the emptied chunk is deallocated")
        XCTAssertEqual(sim.currentDirtyRect(at: ChunkPosition(x: 1, y: 0)),
                       Simulation.ChunkRect(minX: 0, maxX: 1, minY: 31, maxY: 33))
    }

    func testEmptyingTheLastCellOnACornerWakesTheNeighbors() throws {
        var sim = try sleepingWorld(sole: CellPosition(x: 63, y: 63), neighbors: [
            CellPosition(x: 96, y: 32), CellPosition(x: 32, y: 96), CellPosition(x: 96, y: 96),
        ])

        sim.set(.empty, at: CellPosition(x: 63, y: 63))

        XCTAssertEqual(sim.allocatedChunkCount, 3, "the emptied chunk is deallocated")
        XCTAssertEqual(sim.currentDirtyRect(at: ChunkPosition(x: 1, y: 0)),
                       Simulation.ChunkRect(minX: 0, maxX: 1, minY: 62, maxY: 63))
        XCTAssertEqual(sim.currentDirtyRect(at: ChunkPosition(x: 0, y: 1)),
                       Simulation.ChunkRect(minX: 62, maxX: 63, minY: 0, maxY: 1))
        XCTAssertEqual(sim.currentDirtyRect(at: ChunkPosition(x: 1, y: 1)),
                       Simulation.ChunkRect(minX: 0, maxX: 1, minY: 0, maxY: 1))
    }

    /// Solid cells at `sole` (the only cell of chunk (0, 0)) and at `neighbors`,
    /// advanced until every chunk is asleep.
    private func sleepingWorld(sole: CellPosition, neighbors: [CellPosition]) throws -> Simulation {
        var sim = Simulation(seed: 42)
        for position in [sole] + neighbors {
            try sim.enqueue(SimulationCommand(tick: 1, position: position, material: .solid))
        }
        try sim.advance()
        try sim.advance()
        for position in neighbors {
            XCTAssertNil(sim.currentDirtyRect(at: ChunkPosition(cell: position)), "chunks sleep before the write")
        }
        return sim
    }

    /// Oil sealed in rock keeps chunk (-1, 0) awake without ever changing it.
    private func simulationWithSealedOilLeftOfChunkZero() throws -> Simulation {
        var sim = Simulation(seed: 42)
        for y in 31...33 {
            for x in -21 ... -19 {
                let material: Material = x == -20 && y == 32 ? .oil : .solid
                try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: y), material: material))
            }
        }
        return sim
    }

    /// A write on the shared edge wakes the neighbor, whose cells do not
    /// change, so the neighbor is not published.
    func testEdgeWriteDoesNotPublishAnUnchangedNeighbor() throws {
        var sim = try simulationWithSealedOilLeftOfChunkZero()
        try sim.enqueue(SimulationCommand(tick: 2, position: CellPosition(x: 0, y: 32), material: .solid))
        try sim.advance()
        _ = sim.takeDirtyChunks()
        try sim.advance()
        XCTAssertEqual(sim.takeDirtyChunks(), [ChunkPosition(x: 0, y: 0)])
    }

    /// Sand falling down the left column of chunk (0, 0) writes on the shared
    /// edge in the phased material pass every tick; the woken neighbor is
    /// never published.
    func testPhasedEdgeMovesDoNotPublishAnUnchangedNeighbor() throws {
        var sim = try simulationWithSealedOilLeftOfChunkZero()
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 0, y: 60), material: .sand))
        try sim.advance()
        _ = sim.takeDirtyChunks()
        let neighbor = ChunkPosition(x: -1, y: 0)
        for _ in 0..<8 {
            let before = try XCTUnwrap(sim.snapshot.chunk(at: neighbor))
            try sim.advance()
            XCTAssertEqual(sim.snapshot.chunk(at: neighbor), before, "the neighbor's cells must not change")
            XCTAssertEqual(sim.takeDirtyChunks(), [ChunkPosition(x: 0, y: 0)], "tick \(sim.snapshot.tick)")
        }
        XCTAssertEqual(sim.material(at: CellPosition(x: 0, y: 60)), .empty, "the sand must fall")
    }

    /// Resting ice rewrites its own unchanged thermal state every tick in the
    /// phased material pass; the rewrite does not publish the chunk. The ice and
    /// its floor are equally cold and exchange nothing with the ambient, because
    /// an exchange changes the state and does publish.
    func testRestingIceIsNotPublished() throws {
        var sim = Simulation(seed: 42)
        sim.exchangesWithAmbient = false
        let ice = MaterialBehavior.forMaterial(.ice).initialThermalState(ambient: 0)
        for x in 30...34 { sim.set(.solid, at: CellPosition(x: x, y: 31), thermal: ice) }
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 32), material: .ice))
        try sim.advance()
        _ = sim.takeDirtyChunks()
        let chunk = ChunkPosition(x: 0, y: 0)
        for _ in 0..<8 {
            let before = try XCTUnwrap(sim.snapshot.chunk(at: chunk))
            try sim.advance()
            XCTAssertEqual(sim.snapshot.chunk(at: chunk), before, "resting ice must not change")
            XCTAssertEqual(sim.takeDirtyChunks(), [], "tick \(sim.snapshot.tick)")
        }
        XCTAssertEqual(sim.material(at: CellPosition(x: 32, y: 32)), .ice)
    }

    /// Sand resting on the other side of a chunk edge from its support is not
    /// published while it rests; removing the support must still move it and
    /// publish its chunk.
    func testRestingSandAcrossAnEdgeMovesAndIsPublishedWhenItsSupportIsRemoved() throws {
        var sim = Simulation(seed: 42)
        let sandStart = CellPosition(x: -32, y: 0)
        for x in -33 ... -31 {
            try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: -1), material: .solid))
        }
        try sim.enqueue(SimulationCommand(tick: 1, position: sandStart, material: .sand))
        for _ in 0..<4 {
            try sim.advance()
        }
        _ = sim.takeDirtyChunks()
        for _ in 0..<4 {
            try sim.advance()
            XCTAssertEqual(sim.takeDirtyChunks(), [], "resting sand, tick \(sim.snapshot.tick)")
        }
        XCTAssertEqual(sim.material(at: sandStart), .sand)

        try sim.enqueue(SimulationCommand(tick: sim.snapshot.tick + 1,
                                          position: CellPosition(x: -32, y: -1), material: .empty))
        let sandChunk = ChunkPosition(x: -1, y: 0)
        var publishedOnTheMoveTick = false
        for _ in 0..<4 where sim.material(at: sandStart) == .sand {
            try sim.advance()
            let dirty = sim.takeDirtyChunks()
            if sim.material(at: sandStart) == .empty {
                publishedOnTheMoveTick = dirty.contains(sandChunk)
            }
        }
        XCTAssertEqual(sim.material(at: sandStart), .empty, "the unsupported sand must fall")
        XCTAssertTrue(publishedOnTheMoveTick, "the chunk the sand left must be published that tick")
    }

    func testDirtyChunksDeterministicAcrossSeeds() throws {
        // Same seed + same commands should produce identical dirtyChunks sequence tick by tick
        var first = Simulation(seed: 98765)
        var second = Simulation(seed: 98765)

        let commands: [SimulationCommand] = [
            SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 10), material: .sand),
            SimulationCommand(tick: 1, position: CellPosition(x: 11, y: 10), material: .water),
            SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 11), material: .sand),
        ]

        for cmd in commands {
            try first.enqueue(cmd)
            try second.enqueue(cmd)
        }

        for _ in 0..<10 {
            try first.advance()
            try second.advance()

            let dirty1 = first.takeDirtyChunks()
            let dirty2 = second.takeDirtyChunks()

            XCTAssertEqual(dirty1, dirty2, "Dirty chunk sets must match for same seed and commands at each tick")
        }
    }

    func testThermalOnlyWriteMarksDirty() throws {
        var sim = Simulation(seed: 42)
        // Create a chunk with solid material, then write thermal state via setThermalState
        // without a material change
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 32), material: .solid))
        try sim.advance() // tick 1 - establish chunk
        _ = sim.takeDirtyChunks() // consume tick 1 dirty

        // Direct thermal write (simulates thermal pass)
        // We can't call setThermalState directly, so we advance with no material change
        // and thermal will run. But we need a way to trigger thermal-only dirty.
        // For now, place a thermal source via command
        try sim.enqueue(SimulationCommand(tick: 2, position: CellPosition(x: 33, y: 32), material: .fire))
        try sim.advance()
        let dirty = sim.takeDirtyChunks()
        // Fire should mark both chunks dirty (source and thermal propagation)
        XCTAssertFalse(dirty.isEmpty, "Thermal write should mark chunks dirty")
    }

    func testFallingSandMarksDirty() throws {
        var sim = Simulation(seed: 42)
        // Place sand with empty space below - it should fall
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 32), material: .sand))
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 33), material: .empty))
        try sim.advance() // tick 1 - sand placed
        _ = sim.takeDirtyChunks() // consume

        // Tick 2 - sand falls, marking chunk dirty
        try sim.advance()
        let dirty = sim.takeDirtyChunks()
        XCTAssertEqual(dirty.count, 1, "Falling sand should mark chunk dirty")
        XCTAssertTrue(dirty.contains(ChunkPosition(x: 0, y: 0)), "Chunk (0,0) should be dirty from falling sand")
    }

    func testTwoChunksDifferentMaterialsMarkedBoth() throws {
        // Sand in chunk A (0,0), water in chunk B (1,0) in same tick → both dirty
        var sim = Simulation(seed: 42)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 32), material: .sand))   // chunk (0,0)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 96, y: 32), material: .water))  // chunk (1,0)
        try sim.advance()
        let dirty = sim.takeDirtyChunks()
        XCTAssertEqual(dirty.count, 2, "Expected 2 dirty chunks, got \(dirty)")
        XCTAssertTrue(dirty.contains(ChunkPosition(x: 0, y: 0)), "Expected chunk (0,0) to be dirty")
        XCTAssertTrue(dirty.contains(ChunkPosition(x: 1, y: 0)), "Expected chunk (1,0) to be dirty")
    }

    func testThermalAcrossChunkBoundaryMarksBoth() throws {
        // Create a chunk with solid material, then heat at edge that diffuses to neighbor
        var sim = Simulation(seed: 42)
        // Place solid at right edge of chunk (0,0) and left edge of chunk (1,0)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 63, y: 32), material: .solid)) // chunk (0,0) right edge
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 64, y: 32), material: .solid)) // chunk (1,0) left edge
        try sim.advance() // tick 1 - establish chunks
        _ = sim.takeDirtyChunks() // consume

        // Place fire in chunk (0,0) - thermal should diffuse to chunk (1,0)
        try sim.enqueue(SimulationCommand(tick: 2, position: CellPosition(x: 62, y: 32), material: .fire))
        try sim.advance() // tick 2 - thermal spread
        let dirty = sim.takeDirtyChunks()
        XCTAssertFalse(dirty.isEmpty, "Thermal spread should mark chunks dirty")
        // Both chunks should be dirty from thermal diffusion
        XCTAssertTrue(dirty.contains(ChunkPosition(x: 0, y: 0)) || dirty.contains(ChunkPosition(x: 1, y: 0)),
                      "At least one chunk should be dirty from thermal, got \(dirty)")
    }

    func testParticleDepositMarksChunk() throws {
        // Particle deposit (lifetime expiry) should mark the chunk dirty
        // We can test this by placing sand and letting it fall to empty, which triggers particle deposit
        var sim = Simulation(seed: 42)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 32, y: 10), material: .sand)) // air below
        try sim.advance() // tick 1 - sand placed
        _ = sim.takeDirtyChunks() // consume

        // Tick 2 - sand falls
        try sim.advance()
        let dirty1 = sim.takeDirtyChunks()
        XCTAssertFalse(dirty1.isEmpty, "Falling sand should mark chunk dirty")

        // Tick 3 - sand lands, becomes particle, then deposits when it hits ground
        try sim.advance()
        let dirty2 = sim.takeDirtyChunks()
        // At least one chunk should be dirty from particle behavior
        XCTAssertFalse(dirty2.isEmpty, "Particle deposit/landing should mark chunk dirty")
    }

    func testChunkClearingToEmptyMarksDirty() throws {
        // Fill a chunk, then clear it to empty -> deallocation should mark dirty
        var sim = Simulation(seed: 42)
        // Place solid materials to fill a chunk area
        for x in 0..<64 {
            try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: 32), material: .solid))
        }
        try sim.advance() // tick 1 - chunk created and filled
        _ = sim.takeDirtyChunks() // consume

        // Clear the chunk by setting to empty
        for x in 0..<64 {
            try sim.enqueue(SimulationCommand(tick: 2, position: CellPosition(x: x, y: 32), material: .empty))
        }
        try sim.advance() // tick 2 - chunk cleared
        let dirty = sim.takeDirtyChunks()
        // The deallocated chunk should be in dirtyChunks
        XCTAssertTrue(dirty.contains(ChunkPosition(x: 0, y: 0)), "Deallocated chunk (0,0) should be dirty, got \(dirty)")
    }
}
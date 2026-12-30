import WorldTestSupport
import XCTest
@testable import SimulationCore

/// Phased-schedule cases at the edges of the chunk table: frozen chunks beside
/// the active region, every liquid's reach, chunks outside `worldRect`, and
/// cells at the +-1,000,000 coordinate bound. Each test compares one and four
/// workers after every tick.
final class PhasedScheduleBoundaryTests: XCTestCase {
    /// One rectangle of material placed at tick 1.
    private struct Fill {
        let material: Material
        let x: Range<Int>
        let y: Range<Int>
    }

    private static let materialRegion = ChunkRegion(x: -1...0, y: -1...0)

    // MARK: - Frozen chunks

    /// Chunks outside `activeChunks` next to a chunk with moving sand and
    /// water: they are read-only table entries. Their cells and buffers stay
    /// untouched, edge wakes reach the existing ones (the corner one included)
    /// without publishing them, no chunk appears outside the table, and one
    /// and four workers agree.
    func testFrozenChunksNextToTheActiveRegionKeepCellsAndBuffersAndAreWokenUnpublished() throws {
        let active = ChunkRegion(x: 0...0, y: 0...0)
        let frozenPositions = [ChunkPosition(x: 1, y: 0), ChunkPosition(x: 0, y: -1), ChunkPosition(x: 1, y: -1)]
        let fills = [
            // Active chunk (0, 0): sand and water fall onto the frozen chunk below and slide to its right edge.
            Fill(material: .sand, x: 20..<44, y: 6..<30),
            Fill(material: .water, x: 50..<64, y: 20..<40),
            // Frozen chunk (1, 0): sand that would fall if it were active.
            Fill(material: .sand, x: 64..<90, y: 5..<20),
            // Frozen chunk (0, -1): water that would flow if it were active.
            Fill(material: .water, x: 0..<64, y: -20 ..< -4),
            // Frozen corner chunk (1, -1): sand keeps it acting, so a corner wake stays in its dirty rect.
            Fill(material: .sand, x: 64..<70, y: -10 ..< -5),
        ]
        var simulations = try [1, 4].map { workers in
            var simulation = Simulation(seed: 2001, schedule: try .phased(workers: workers))
            simulation.auditsPhasedReach = true
            try place(fills, into: &simulation)
            _ = simulation.takeDirtyChunks()
            _ = simulation.takeRemovedChunks()
            return simulation
        }
        // Each simulation is compared with its own baseline: buffer identities are per instance.
        let baselines = simulations.map(\.snapshot)
        let baselineDigest = baselines[0].digest
        XCTAssertEqual(baselines[1].digest, baselineDigest)
        for position in frozenPositions {
            XCTAssertNotNil(baselines[0].chunk(at: position), "frozen chunk \(position) must exist")
        }
        XCTAssertNil(baselines[0].chunk(at: ChunkPosition(x: -1, y: 0)), "an absent neighbour must stay absent")
        // The sides facing the active chunk start outside every frozen dirty rect.
        for simulation in simulations {
            XCTAssertGreaterThan(try XCTUnwrap(simulation.currentDirtyRect(at: frozenPositions[0])).minY, 0)
            XCTAssertLessThan(try XCTUnwrap(simulation.currentDirtyRect(at: frozenPositions[1])).maxY, 63)
            XCTAssertLessThan(try XCTUnwrap(simulation.currentDirtyRect(at: frozenPositions[2])).maxY, 63)
        }

        var publishedFrozen: Set<ChunkPosition> = []
        for tick in 1...40 {
            for index in simulations.indices {
                try simulations[index].advance(activeChunks: active)
            }
            let snapshots = simulations.map(\.snapshot)
            XCTAssertEqual(snapshots[1].digest, snapshots[0].digest, "workers differ at tick \(tick)")
            for index in simulations.indices {
                let incremental = simulations[index].incrementalSnapshot
                XCTAssertEqual(simulations[index].dirtyChunkCount, incremental.dirty.count + incremental.removed.count,
                               "raw dirty set differs from published dirty plus removed at tick \(tick)")
                publishedFrozen.formUnion(incremental.dirty.map(\.position).filter(frozenPositions.contains))
                _ = simulations[index].takeDirtyChunks()
                _ = simulations[index].takeRemovedChunks()
                for position in frozenPositions {
                    guard let before = baselines[index].chunk(at: position), let after = snapshots[index].chunk(at: position) else {
                        XCTFail("frozen chunk \(position) vanished at tick \(tick)")
                        return
                    }
                    XCTAssertEqual(after.cells, before.cells, "frozen chunk \(position) changed at tick \(tick)")
                    let note = "frozen chunk \(position) buffer replaced at tick \(tick), workers index \(index)"
                    XCTAssertEqual(after.cellsBuffer.bufferIdentity, before.cellsBuffer.bufferIdentity, "cells: \(note)")
                    XCTAssertEqual(after.thermalBuffer.bufferIdentity, before.thermalBuffer.bufferIdentity, "thermal: \(note)")
                    XCTAssertEqual(after.velocityBuffer.bufferIdentity, before.velocityBuffer.bufferIdentity, "velocity: \(note)")
                    XCTAssertEqual(after.travelRemainderBuffer.bufferIdentity, before.travelRemainderBuffer.bufferIdentity,
                                   "remainder: \(note)")
                }
                XCTAssertNil(snapshots[index].chunk(at: ChunkPosition(x: -1, y: 0)), "no chunk may appear outside the table")
            }
        }
        XCTAssertNotEqual(simulations[0].snapshot.digest, baselineDigest, "the active chunk must move")
        for simulation in simulations {
            XCTAssertEqual(simulation.currentDirtyRect(at: frozenPositions[0])?.minY, 0, "bottom-edge wake")
            XCTAssertEqual(simulation.currentDirtyRect(at: frozenPositions[1])?.maxY, 63, "wake from above")
            XCTAssertEqual(simulation.currentDirtyRect(at: frozenPositions[2])?.maxY, 63, "corner wake")
        }
        XCTAssertEqual(publishedFrozen, [], "edge wakes must NOT publish frozen neighbours whose cells do not change")
        XCTAssertGreaterThan(simulations[0].phasedDiagnostics.maxObservedReach, 0)
    }

    // MARK: - Reach of every liquid

    func testEveryLiquidAndGoldStaysWithinTheReachAndWorkerCountsAgree() throws {
        let materials: [Material] = [.lava, .acid, .ice, .slime, .blood, .magicLiquid, .gold, .water, .oil]
        for (offset, material) in materials.enumerated() {
            let reach = try runScene(seed: 3000 + UInt64(offset), ticks: 24, fills: [
                Fill(material: material, x: -16..<16, y: -36 ..< -20),
            ])
            XCTAssertGreaterThan(reach, 0, "\(material): the reach audit must record accesses")
            XCTAssertLessThanOrEqual(reach, PhasedChunkTable.maximumReach, "\(material) reached past the phased reach")
        }
    }

    func testSteamIsCappedAtTheReachAndWorkerCountsAgree() throws {
        let reach = try runScene(seed: 3100, ticks: 40, fills: [
            Fill(material: .steam, x: -24..<24, y: -50 ..< -30),
            Fill(material: .solid, x: -30..<30, y: 20..<21),
        ])
        XCTAssertGreaterThan(reach, 0)
        XCTAssertLessThanOrEqual(reach, PhasedChunkTable.maximumReach)
    }

    func testMixedReactionsStayWithinTheReachAndWorkerCountsAgree() throws {
        let reach = try runScene(seed: 3200, ticks: 60, fills: [
            Fill(material: .lava, x: -40 ..< -20, y: -50 ..< -30),
            Fill(material: .water, x: -20..<0, y: -50 ..< -30),
            Fill(material: .acid, x: 0..<20, y: -50 ..< -30),
            Fill(material: .ice, x: 20..<40, y: -50 ..< -30),
            Fill(material: .slime, x: -40..<0, y: -30 ..< -20),
            Fill(material: .blood, x: 0..<20, y: -30 ..< -20),
            Fill(material: .gold, x: 20..<40, y: -30 ..< -20),
            Fill(material: .magicLiquid, x: -40..<40, y: -20 ..< -16),
            Fill(material: .fire, x: -40..<40, y: -52 ..< -51),
        ])
        XCTAssertGreaterThan(reach, 0)
        XCTAssertLessThanOrEqual(reach, PhasedChunkTable.maximumReach)
    }

    func testLavaFlowingThroughFireStaysWithinTheReachAndWorkerCountsAgree() throws {
        let fire = Fill(material: .fire, x: -16..<16, y: -48 ..< -37)
        var lavaInFire = 0
        var fireAlive = 0
        let reach = try runScene(seed: 3300, ticks: 40, fills: [
            Fill(material: .lava, x: -8..<8, y: -36 ..< -30),
            fire,
        ], inspect: { tick, snapshot in
            guard tick == 10 else { return }
            let counts = try materialCounts(snapshot, x: fire.x, y: fire.y)
            lavaInFire = counts[.lava, default: 0]
            fireAlive = counts[.fire, default: 0]
        })
        // Checked at tick 10 because fire dies after 32 turns: by the end of the run the lava sits in the
        // fire rectangle even when fire blocks it. Fire passable, all 96 lava cells (16 × 6) are inside the
        // still-burning fire at tick 10 (observed 96); fire impassable, the lava rests on it and none are.
        XCTAssertGreaterThan(lavaInFire, 0, "lava must enter fire while the fire is alive")
        XCTAssertGreaterThan(fireAlive, 0, "fire still alive at the checkpoint")
        XCTAssertGreaterThan(reach, 0)
        XCTAssertLessThanOrEqual(reach, PhasedChunkTable.maximumReach)
    }

    // MARK: - Acid on the hardness-scaled tiers

    /// Acid rolls against every hardness-scaled tier on one and four workers,
    /// and a world saved mid-corrosion and restored goes on as the unsaved one.
    func testAcidOnTiersAgreesAcrossWorkerCountsAndAfterASaveMidCorrosion() throws {
        let tiers: [Material] = [.topsoil, .sandstone, .denseRock, .volcanicRock, .permafrost, .coal, .wood]
        let fills = [
            Fill(material: .metal, x: -36..<36, y: -41 ..< -40),
            Fill(material: .metal, x: -36 ..< -35, y: -40 ..< -20),
            Fill(material: .metal, x: 35..<36, y: -40 ..< -20),
            Fill(material: .acid, x: -35..<35, y: -34 ..< -28),
        ] + tiers.enumerated().map { index, material in
            Fill(material: material, x: -35 + 10 * index ..< -25 + 10 * index, y: -40 ..< -34)
        }
        let seed: UInt64 = DailyWorld.seed
        let saveTick = 20
        let endTick = 40
        let tierCells = tiers.count * 10 * 6
        func tierCount(_ snapshot: SimulationSnapshot) -> Int {
            let counts = materialCounts(snapshot)
            return tiers.reduce(0) { $0 + counts[$1, default: 0] }
        }

        var survivors = 0
        _ = try runScene(seed: seed, ticks: endTick, fills: fills, inspect: { tick, snapshot in
            if tick == saveTick { survivors = tierCount(snapshot) }
        })
        XCTAssertLessThan(survivors, tierCells, "acid has dissolved some tier cells by the save")
        XCTAssertGreaterThan(survivors, 0, "some tier cells are left at the save")

        var simulation = Simulation(seed: seed, schedule: try .phased(workers: 4))
        try place(fills, into: &simulation)
        for _ in 0..<saveTick {
            try simulation.advance(activeChunks: Self.materialRegion)
        }
        let run = BeaconRun(seed: seed, course: BeaconCourse(seed: seed), simulation: simulation,
                            character: FixtureCharacter(), collected: [false, false], outcome: .playing,
                            facing: 1, pulseCooldown: 0, pulseFlash: [], pulseFlashRemaining: 0,
                            health: 3, damageCooldown: 0, lastDamageSource: nil, ventCooling: 0,
                            warden: ChimeWarden(position: CellPosition(x: 0, y: -1)))
        let codec = SaveCodec()
        var restored = try codec.decode(try codec.encode(run)).simulation
        XCTAssertEqual(restored.snapshot.digest, simulation.snapshot.digest, "after restore")
        for tick in saveTick + 1...endTick {
            try simulation.advance(activeChunks: Self.materialRegion)
            try restored.advance(activeChunks: Self.materialRegion)
            XCTAssertEqual(restored.snapshot.digest, simulation.snapshot.digest, "tick \(tick)")
        }
        XCTAssertLessThan(tierCount(simulation.snapshot), survivors, "corrosion goes on after the restore")
    }

    // MARK: - Chunks outside worldRect

    /// Sand falls from a chunk inside a small `worldRect` through chunks that
    /// are not stored in it: a provisional chunk is committed to the overflow
    /// storage, and a chunk the sand has left is deallocated, with the same
    /// published chunk set and digest on one and four workers.
    func testOverflowChunksAreCommittedAndDeallocatedLikeStoredOnes() throws {
        let worldRect = ChunkRegion(x: -1...0, y: -1...0)
        let region = ChunkRegion(x: -1...0, y: -8...0)
        let fills = [Fill(material: .sand, x: 0..<8, y: -70 ..< -60)]
        let sandCount = 8 * 10
        var simulations = try [1, 4].map { workers in
            var simulation = Simulation(seed: 4001, worldRect: worldRect, schedule: try .phased(workers: workers))
            simulation.auditsPhasedReach = true
            try place(fills, into: &simulation)
            return simulation
        }
        let overflowFirst = ChunkPosition(x: 0, y: -2)
        let overflowCreated = ChunkPosition(x: 0, y: -3)
        var sawCreated = false
        var sawRemoved = false
        for tick in 1...90 {
            for index in simulations.indices {
                try simulations[index].advance(activeChunks: region)
            }
            let snapshots = simulations.map(\.snapshot)
            let incremental = simulations.map(\.incrementalSnapshot)
            guard snapshots[1].digest == snapshots[0].digest,
                  incremental[1].allKeys == incremental[0].allKeys,
                  incremental[1].removed == incremental[0].removed else {
                XCTFail("one and four workers differ at tick \(tick)")
                return
            }
            for index in simulations.indices {
                XCTAssertEqual(simulations[index].dirtyChunkCount,
                               incremental[index].dirty.count + incremental[index].removed.count, "tick \(tick)")
                _ = simulations[index].takeDirtyChunks()
                _ = simulations[index].takeRemovedChunks()
            }
            if incremental[0].allKeys.contains(overflowCreated) { sawCreated = true }
            if incremental[0].removed.contains(overflowFirst) { sawRemoved = true }
            XCTAssertEqual(materialCounts(snapshots[0])[.sand], sandCount, "sand must be conserved at tick \(tick)")
        }
        XCTAssertTrue(sawCreated, "a provisional chunk outside worldRect must be committed")
        XCTAssertTrue(sawRemoved, "an emptied chunk outside worldRect must be deallocated")
        XCTAssertLessThanOrEqual(simulations[0].phasedDiagnostics.maxObservedReach, PhasedChunkTable.maximumReach)
    }

    // MARK: - Coordinate bounds

    /// Sand, water and steam packed against all four coordinate limits: a
    /// phased tick neither traps nor writes or creates anything past the
    /// limits, and one and four workers agree.
    func testCellsAtTheCoordinateLimitsDoNotTrapOrLeaveTheBounds() throws {
        let limit = Simulation.coordinateBounds.upperBound
        XCTAssertEqual(limit, 1_000_000)
        let fills = [
            Fill(material: .sand, x: (limit - 10)..<(limit + 1), y: (limit - 10)..<(limit + 1)),
            Fill(material: .water, x: (limit - 10)..<(limit + 1), y: (-limit)..<(-limit + 10)),
            Fill(material: .steam, x: (-limit)..<(-limit + 10), y: (limit - 10)..<(limit + 1)),
            Fill(material: .sand, x: (-limit)..<(-limit + 10), y: (-limit + 5)..<(-limit + 15)),
            Fill(material: .water, x: (-limit)..<(-limit + 10), y: (limit - 40)..<(limit - 30)),
            Fill(material: .solid, x: 0..<4, y: 0..<4),
        ]
        let counted: [Material] = [.sand, .water]
        var simulations = try [1, 4].map { workers in
            var simulation = Simulation(seed: 5001, schedule: try .phased(workers: workers))
            simulation.auditsPhasedReach = true
            try place(fills, into: &simulation)
            return simulation
        }
        let initialCounts = materialCounts(simulations[0].snapshot)
        let chunkLimit = limit / Simulation.chunkWidth
        for tick in 1...40 {
            for index in simulations.indices {
                try simulations[index].advance()
            }
            let snapshots = simulations.map(\.snapshot)
            guard snapshots[1].digest == snapshots[0].digest else {
                XCTFail("one and four workers differ at tick \(tick)")
                return
            }
            for key in snapshots[0].chunks.fullKeys {
                XCTAssertTrue((-chunkLimit...chunkLimit).contains(key.x) && (-chunkLimit...chunkLimit).contains(key.y),
                              "chunk \(key) lies past the coordinate bounds at tick \(tick)")
            }
            for chunk in snapshots[0].fullChunks {
                for (index, material) in chunk.cells.enumerated() where material != .empty {
                    let x = chunk.position.x * Simulation.chunkWidth + index % Simulation.chunkWidth
                    let y = chunk.position.y * Simulation.chunkWidth + index / Simulation.chunkWidth
                    guard Simulation.coordinateBounds.contains(x), Simulation.coordinateBounds.contains(y) else {
                        XCTFail("\(material) at (\(x), \(y)) is past the coordinate bounds at tick \(tick)")
                        return
                    }
                }
            }
        }
        let finalCounts = materialCounts(simulations[0].snapshot)
        for material in counted {
            XCTAssertEqual(finalCounts[material], initialCounts[material], "\(material) must be conserved")
        }
        XCTAssertGreaterThan(simulations[0].phasedDiagnostics.maxObservedReach, 0)
    }

    // MARK: - Helpers

    /// Runs the same scene on one and four workers inside `materialRegion`,
    /// requires equal digests after setup and every tick and the raw dirty set
    /// invariant, hands `inspect` the one-worker snapshot after every tick, and
    /// returns the largest observed reach.
    private func runScene(seed: UInt64, ticks: Int, fills: [Fill],
                          inspect: (_ tick: Int, _ snapshot: SimulationSnapshot) throws -> Void = { _, _ in },
                          file: StaticString = #filePath, line: UInt = #line) throws -> Int {
        var simulations = try [1, 4].map { workers in
            var simulation = Simulation(seed: seed, schedule: try .phased(workers: workers))
            simulation.auditsPhasedReach = true
            try place(fills, into: &simulation)
            return simulation
        }
        let initialDigest = simulations[0].snapshot.digest
        XCTAssertEqual(simulations[1].snapshot.digest, initialDigest, "after setup", file: file, line: line)
        var maxObservedReach = 0
        for tick in 1...ticks {
            for index in simulations.indices {
                try simulations[index].advance(activeChunks: Self.materialRegion)
                maxObservedReach = max(maxObservedReach, simulations[index].phasedDiagnostics.maxObservedReach)
                let incremental = simulations[index].incrementalSnapshot
                guard simulations[index].dirtyChunkCount == incremental.dirty.count + incremental.removed.count else {
                    XCTFail("raw dirty set differs from published dirty plus removed at tick \(tick)",
                            file: file, line: line)
                    return maxObservedReach
                }
            }
            guard simulations[1].snapshot.digest == simulations[0].snapshot.digest else {
                XCTFail("one and four workers differ at tick \(tick)", file: file, line: line)
                return maxObservedReach
            }
            try inspect(tick, simulations[0].snapshot)
        }
        XCTAssertNotEqual(simulations[0].snapshot.digest, initialDigest, "the scene must change while measured",
                          file: file, line: line)
        return maxObservedReach
    }

    /// Enqueues `fills` for tick 1 and runs that tick.
    private func place(_ fills: [Fill], into simulation: inout Simulation) throws {
        for fill in fills {
            for y in fill.y {
                for x in fill.x {
                    try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: y),
                                                             material: fill.material))
                }
            }
        }
        try simulation.advance()
    }

    private func materialCounts(_ snapshot: SimulationSnapshot) -> [Material: Int] {
        var counts: [Material: Int] = [:]
        for chunk in snapshot.fullChunks {
            for material in chunk.cells where material != .empty {
                counts[material, default: 0] += 1
            }
        }
        return counts
    }

    /// Material counts of the cells of `snapshot` in one rectangle.
    private func materialCounts(_ snapshot: SimulationSnapshot, x: Range<Int>, y: Range<Int>) throws -> [Material: Int] {
        var counts: [Material: Int] = [:]
        for cellY in y {
            for cellX in x {
                counts[try snapshot.material(at: CellPosition(x: cellX, y: cellY)), default: 0] += 1
            }
        }
        return counts
    }
}

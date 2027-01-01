import XCTest
@testable import SimulationCore

/// The residency gate of `Simulation`: allocation only in resident chunks, and
/// the external-write flag set by every writer outside the material pass.
final class SimulationResidencyTests: XCTestCase {
    /// A 4 × 4-chunk gated world: chunks x 0...3, y -4...-1.
    private let worldRect = ChunkRegion(x: 0...3, y: -4 ... -1)

    private func gatedSimulation(seed: UInt64 = 7) throws -> Simulation {
        try Simulation(seed: seed, streamingWorldRect: worldRect, workers: 1)
    }

    /// Content of `position` with `material(localX, localY)` per cell and the
    /// material's initial thermal state.
    private func content(_ position: ChunkPosition,
                         _ material: (Int, Int) -> Material = { _, _ in .empty }) -> ChunkSnapshot {
        var cells = [Material](repeating: .empty, count: 4_096)
        var thermal = [ThermalCellState](repeating: .zero, count: 4_096)
        for index in 0..<4_096 {
            let value = material(index % 64, index / 64)
            cells[index] = value
            thermal[index] = MaterialBehavior.forMaterial(value).initialThermalState(ambient: 0)
        }
        return ChunkSnapshot(position: position, cells: cells, thermalStates: thermal)
    }

    private func cell(_ chunk: ChunkPosition, _ localX: Int, _ localY: Int) -> CellPosition {
        CellPosition(x: chunk.x * 64 + localX, y: chunk.y * 64 + localY)
    }

    private func region(_ positions: [ChunkPosition]) -> ChunkRegion {
        ChunkRegion(x: positions.map(\.x).min()!...positions.map(\.x).max()!,
                    y: positions.map(\.y).min()!...positions.map(\.y).max()!)
    }

    private func assertAllocatedWithinResident(_ simulation: Simulation, file: StaticString = #filePath,
                                               line: UInt = #line) {
        XCTAssertTrue(simulation.snapshot.chunks.fullKeys.isSubset(of: simulation.residentChunks),
                      "allocated chunks outside the resident set", file: file, line: line)
        XCTAssertTrue(simulation.verifyAllocatedIndex(), file: file, line: line)
    }

    // MARK: - Allocation gate

    func testGatedSimulationDropsWritesOutsideResidentChunks() throws {
        var simulation = try gatedSimulation()
        XCTAssertTrue(simulation.isResidencyGated)
        XCTAssertEqual(simulation.allocatedChunkCount, 0)
        let resident = ChunkPosition(x: 1, y: -2)
        let outside = ChunkPosition(x: 2, y: -2)
        try simulation.installResidentChunk(content(resident), externallyModified: false)
        XCTAssertEqual(simulation.allocatedChunkCount, 0, "all-empty content allocates nothing")

        try simulation.enqueue(SimulationCommand(tick: 1, position: cell(resident, 5, 40), material: .solid))
        try simulation.enqueue(SimulationCommand(tick: 1, position: cell(outside, 5, 40), material: .solid))
        try simulation.advance(activeChunks: region([resident]))
        simulation.set(.solid, at: cell(outside, 6, 6))
        simulation.set(.sand, at: CellPosition(x: 10_000, y: 10_000))

        XCTAssertEqual(simulation.material(at: cell(resident, 5, 40)), .solid)
        XCTAssertEqual(simulation.material(at: cell(outside, 5, 40)), .empty)
        XCTAssertEqual(simulation.material(at: cell(outside, 6, 6)), .empty)
        XCTAssertEqual(simulation.allocatedChunkCount, 1)
        XCTAssertEqual(simulation.snapshot.chunks.fullKeys, [resident])
        assertAllocatedWithinResident(simulation)
    }

    func testProjectileIntoVoidAllocatesNothing() throws {
        var simulation = try gatedSimulation()
        let resident = ChunkPosition(x: 1, y: -2)
        try simulation.installResidentChunk(content(resident), externallyModified: false)
        let blueprint = RecipeRegistry.blueprintById["firebolt"]!
        let origin = cell(resident, 32, 32)
        XCTAssertNotEqual(simulation.spawnProjectile(blueprint: blueprint, origin: origin,
                                                     target: CellPosition(x: origin.x + 100, y: origin.y)), 0)
        let explosive = RecipeRegistry.blueprintById["bomb"]!
        _ = simulation.spawnProjectile(blueprint: explosive, origin: origin,
                                       target: CellPosition(x: origin.x - 100, y: origin.y + 50))
        for _ in 0..<400 {
            try simulation.advance(activeChunks: region([resident]))
            assertAllocatedWithinResident(simulation)
        }
        // Unranged projectiles live for 65,535 ticks: the survivors fly on
        // through non-resident space, which reads as empty.
        let survivors = simulation.snapshot.projectiles
        XCTAssertFalse(survivors.isEmpty, "a projectile must still be in flight in the void")
        for projectile in survivors {
            XCTAssertNotEqual(ChunkPosition(cell: projectile.position.cell()), resident,
                              "projectile \(projectile.id) left the resident chunk")
        }
        XCTAssertTrue(simulation.snapshot.chunks.fullKeys.isSubset(of: [resident]))
    }

    /// Pins the removed install edge-wake: resting sand at the bottom row of an
    /// acting chunk falls into a chunk installed below it as soon as that chunk
    /// joins the active region, because every acting cell of an active chunk
    /// lies inside a phased unit, whatever the chunk's dirty rect.
    func testRestingSandAboveNewlyActiveChunkFallsWithoutNeighbourWake() throws {
        var simulation = try gatedSimulation()
        let upper = ChunkPosition(x: 1, y: -1)
        let lower = ChunkPosition(x: 1, y: -2)
        try simulation.installResidentChunk(content(upper) { x, y in x == 20 && y == 0 ? .sand : .empty },
                                            externallyModified: false)
        for _ in 0..<6 {
            try simulation.advance(activeChunks: region([upper]))
        }
        XCTAssertEqual(simulation.material(at: cell(upper, 20, 0)), .sand, "sand rests on the region edge")

        try simulation.installResidentChunk(content(lower), externallyModified: false)
        XCTAssertEqual(simulation.allocatedChunkCount, 1, "the empty lower chunk stays unallocated")
        try simulation.advance(activeChunks: region([upper, lower]))
        try simulation.advance(activeChunks: region([upper, lower]))
        XCTAssertEqual(simulation.material(at: cell(upper, 20, 0)), .empty, "sand left the upper chunk")
        let fallen = (0..<64).contains { simulation.material(at: cell(lower, 20, $0)) == .sand }
        XCTAssertTrue(fallen, "sand fell into the newly active chunk")
        assertAllocatedWithinResident(simulation)
    }

    // MARK: - External-write flag

    /// Installs every chunk of the 4 × 4 world from `contents` (all-empty
    /// where nil), unflagged.
    private func installAll(_ simulation: inout Simulation,
                            _ contents: [ChunkPosition: ChunkSnapshot] = [:]) throws {
        for position in worldRect.positions {
            try simulation.installResidentChunk(contents[position] ?? content(position), externallyModified: false)
        }
    }

    private var everyChunk: ChunkRegion { worldRect }

    private func flagged(_ simulation: Simulation) -> Set<ChunkPosition> {
        Set(worldRect.positions.filter { simulation.isExternallyModified($0) })
    }

    func testEveryExternalWriterFlagsItsChunk() throws {
        let target = ChunkPosition(x: 2, y: -3)
        let floor: (Int, Int) -> Material = { _, y in y < 8 ? .solid : (y == 8 ? .sand : .empty) }

        // Paint command.
        do {
            var simulation = try gatedSimulation()
            try installAll(&simulation)
            try simulation.enqueue(SimulationCommand(tick: 1, position: cell(target, 10, 10), material: .solid))
            try simulation.advance(activeChunks: everyChunk)
            XCTAssertEqual(flagged(simulation), [target], "command")
        }
        // Spell command.
        do {
            var simulation = try gatedSimulation()
            try installAll(&simulation)
            try simulation.enqueue(SimulationCommand(tick: 1, position: cell(target, 10, 10), material: .solid,
                                                     isSpellCommand: true))
            try simulation.advance(activeChunks: everyChunk)
            XCTAssertEqual(flagged(simulation), [target], "spell command")
        }
        // Sealing a cell empty between ticks.
        do {
            var simulation = try gatedSimulation()
            try installAll(&simulation, [target: content(target, floor)])
            simulation.sealCells([cell(target, 30, 8)], with: .empty)
            XCTAssertEqual(simulation.material(at: cell(target, 30, 8)), .empty)
            XCTAssertEqual(flagged(simulation), [target], "sealed cell")
        }
        // Thermal write.
        do {
            var simulation = try gatedSimulation()
            try installAll(&simulation, [target: content(target, floor)])
            XCTAssertTrue(try simulation.setThermalState(ThermalCellState(temperature: 50), at: cell(target, 30, 3)))
            XCTAssertEqual(flagged(simulation), [target], "thermal write")
        }
        // Explosion.
        do {
            var simulation = try gatedSimulation()
            try installAll(&simulation, [target: content(target) { _, _ in .sand }])
            simulation.pendingExplosions.append(ExplosionInput(center: cell(target, 32, 32), radius: 4, power: 100))
            try simulation.advance(activeChunks: everyChunk)
            XCTAssertTrue(flagged(simulation).contains(target), "explosion")
        }
        // Projectile footprint: fired from chunk (1, -3) into a wall deep in the target.
        do {
            var simulation = try gatedSimulation()
            try installAll(&simulation, [target: content(target) { x, _ in x >= 20 ? .solid : .empty }])
            let origin = CellPosition(x: 64 + 40, y: target.y * 64 + 32)
            _ = simulation.spawnProjectile(blueprint: RecipeRegistry.blueprintById["firebolt"]!, origin: origin,
                                           target: CellPosition(x: target.x * 64 + 40, y: origin.y))
            var ticks = 0
            while !simulation.snapshot.projectiles.isEmpty || ticks == 0 {
                try simulation.advance(activeChunks: everyChunk)
                ticks += 1
                XCTAssertLessThan(ticks, 200)
                if ticks >= 200 { break }
            }
            XCTAssertEqual(flagged(simulation), [target], "projectile footprint")
        }
        // Debris deposit: an explosion throws debris; every chunk is then
        // reinstalled unflagged, so only deposits flag chunks afterwards.
        do {
            var simulation = try gatedSimulation()
            let source = ChunkPosition(x: 1, y: -2)
            try installAll(&simulation, [source: content(source) { _, y in y < 40 ? .sand : .empty }])
            simulation.pendingExplosions.append(ExplosionInput(center: cell(source, 32, 38), radius: 6, power: 200))
            try simulation.advance(activeChunks: everyChunk)
            XCTAssertFalse(simulation.snapshot.debris.isEmpty, "the explosion must throw debris")
            for position in worldRect.positions {
                let removed = try simulation.removeResidentChunk(at: position)
                try simulation.installResidentChunk(removed.content ?? content(position), externallyModified: false)
            }
            XCTAssertTrue(flagged(simulation).isEmpty)
            var ticks = 0
            while !simulation.snapshot.debris.isEmpty && ticks < 200 {
                try simulation.advance(activeChunks: everyChunk)
                ticks += 1
            }
            XCTAssertTrue(simulation.snapshot.debris.isEmpty, "every debris particle deposited")
            // No other external writer runs after the reinstall.
            XCTAssertFalse(flagged(simulation).isEmpty, "debris deposit")
        }
        // Rigid-body sand displacement: a body lands on spaced sand grains.
        do {
            var simulation = try gatedSimulation()
            let grains: (Int, Int) -> Material = { x, y in y < 8 ? .solid : (y == 8 && x % 2 == 0 ? .sand : .empty) }
            try installAll(&simulation, [target: content(target, grains)])
            try simulation.enqueueEntityCommand(.spawn(id: 1, width: 6, height: 2,
                                                       position: FixedPoint.fromCells(x: target.x * 64 + 20,
                                                                                      y: target.y * 64 + 20),
                                                       velocity: .zero, angle: .zero, mass: 256, restitution: 0,
                                                       lifetimeTicks: 0), forTick: 1)
            for _ in 0..<40 {
                try simulation.advance(activeChunks: everyChunk)
            }
            XCTAssertEqual(flagged(simulation), [target], "rigid-body sand displacement")
        }
    }

    func testMaterialPassWritesDoNotFlag() throws {
        var simulation = try gatedSimulation()
        let upper = ChunkPosition(x: 1, y: -2)
        let lower = ChunkPosition(x: 1, y: -3)
        try simulation.installResidentChunk(content(upper) { x, y in y > 50 ? (x < 32 ? .sand : .water) : .empty },
                                            externallyModified: false)
        try simulation.installResidentChunk(content(lower) { _, y in y < 4 ? .solid : .empty },
                                            externallyModified: false)
        let before = simulation.snapshot
        for _ in 0..<60 {
            try simulation.advance(activeChunks: region([upper, lower]))
        }
        XCTAssertNotEqual(simulation.snapshot.chunks.chunk(at: upper)?.cells, before.chunks.chunk(at: upper)?.cells)
        XCTAssertNotNil(simulation.snapshot.chunks.chunk(at: lower)?.cells.first { $0 == .sand || $0 == .water },
                        "material crossed into the lower chunk")
        XCTAssertFalse(simulation.isExternallyModified(upper))
        XCTAssertFalse(simulation.isExternallyModified(lower))
    }

    /// Otherwise eviction would drop the chunk and its terrain would regenerate.
    func testExternalWriteThatEmptiesAChunkFlagsItAndStaysEmptyAfterReload() throws {
        var simulation = try gatedSimulation()
        let target = ChunkPosition(x: 1, y: -2)
        let terrain = cell(target, 20, 20)
        try simulation.installResidentChunk(content(target) { x, y in x == 20 && y == 20 ? .solid : .empty },
                                            externallyModified: false)

        simulation.set(.empty, at: terrain)

        XCTAssertEqual(simulation.allocatedChunkCount, 0, "the emptied chunk is deallocated")
        XCTAssertTrue(simulation.isExternallyModified(target))
        let removed = try XCTUnwrap(simulation.removeResidentChunk(at: target))
        XCTAssertTrue(removed.externallyModified)
        XCTAssertNil(removed.content)
        // An externally modified chunk reloads from its stored content, empty here.
        try simulation.installResidentChunk(content(target), externallyModified: removed.externallyModified)
        XCTAssertEqual(simulation.material(at: terrain), .empty)
        XCTAssertTrue(simulation.isExternallyModified(target))
    }
}

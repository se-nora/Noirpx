import XCTest
import GamePresentation
@testable import SimulationCore

/// The levels at their own temperatures: generated rock rests, water and ice
/// follow the level they are in, and a loaded run goes on like the one saved.
final class AmbientLevelTests: XCTestCase {
    private static let seed = DailySeed.seed(for: Date())
    private static let generator = StreamedWorldGenerator(seed: seed)
    private static let cold = ThermalCellState.temperature(celsius: -5)

    // MARK: - Rest

    private func simulation(installing positions: some Sequence<ChunkPosition>) throws -> Simulation {
        var simulation = try Simulation(seed: Self.seed, streamingWorldRect: StreamedWorld.worldChunks, workers: 1)
        simulation.ambientField = .streamedBands(Self.generator)
        for position in positions {
            try simulation.installResidentChunk(Self.generator.simulationChunkContent(at: position),
                                                externallyModified: false)
        }
        return simulation
    }

    /// Whether the generated cells of a chunk all start at the temperature of
    /// their surroundings: no lava or fire, and ice only in level 5.
    private func startsAtRest(_ content: ChunkSnapshot, _ ambients: TileAmbients) -> Bool {
        content.cells.indices.allSatisfy {
            content.cells[$0] == .empty || content.thermalStates[$0].isAtRest(ambient: ambients[cellIndex: $0])
        }
    }

    /// Advances 600 ticks and checks that no heat moved; with `isStatic` also
    /// that no cell changed.
    private func assertRests(_ position: ChunkPosition, isStatic: Bool, _ message: String) throws {
        var simulation = try simulation(installing: [position])
        XCTAssertEqual(simulation.warmTileRows(at: position)?.isEmpty, true, message)
        let before = try XCTUnwrap(simulation.residentChunkContent(at: position))
        let region = ChunkRegion(x: position.x...position.x, y: position.y...position.y)
        for _ in 0..<600 {
            try simulation.advance(activeChunks: region)
        }
        XCTAssertEqual(simulation.thermalExchangeCounts, ThermalExchangeCounts(), message)
        XCTAssertEqual(simulation.phaseChangeCounts, PhaseChangeCounts(), message)
        guard isStatic else { return }
        let after = try XCTUnwrap(simulation.residentChunkContent(at: position))
        XCTAssertEqual(after.cells, before.cells, message)
        XCTAssertEqual(after.thermalStates, before.thermalStates, message)
    }

    private func isStatic(_ content: ChunkSnapshot) -> Bool {
        content.cells.allSatisfy { !MaterialBehavior.acts(for: $0) }
    }

    /// One chunk of still rock from the middle of every level, and one with
    /// moving materials where there is one, water included. Magic liquid is left
    /// out: it turns pitch into fire, so it brings heat of its own.
    func testGeneratedChunksOfEveryLevelRest() throws {
        for level in 1...8 {
            let row = -(StreamedWorldGenerator.bandSpacing * (level - 1) + 2_048) / 64
            var still: ChunkPosition?
            var moving: ChunkPosition?
            for y in stride(from: row, to: row - 20, by: -1) {
                for x in 4..<250 where still == nil || moving == nil {
                    let position = ChunkPosition(x: x, y: y)
                    let content = Self.generator.simulationChunkContent(at: position)
                    guard content.cells.contains(where: { $0 != .empty }),
                          startsAtRest(content, Self.generator.tileAmbients(of: position)) else { continue }
                    if isStatic(content) {
                        still = still ?? position
                    } else if !content.cells.contains(.ice), !content.cells.contains(.magicLiquid) {
                        moving = moving ?? position
                    }
                }
            }
            try assertRests(XCTUnwrap(still, "level \(level)"), isStatic: true, "level \(level), still")
            if let moving {
                try assertRests(moving, isStatic: false, "level \(level), moving")
            } else {
                XCTAssertFalse([4, 5, 7].contains(level), "level \(level) has no chunk with moving materials")
            }
        }
    }

    /// Chunks with two ambient temperatures: rock at rest on both sides of a
    /// border passes no heat across it.
    func testGeneratedChunksAtLevelBordersRest() throws {
        for boundary in 3...7 {
            let depth = StreamedWorldGenerator.bandSpacing * boundary
            let rows = (-(depth + 512) / 64)...(-depth / 64)
            var found: ChunkPosition?
            for x in 4..<250 where found == nil {
                found = rows.lazy.map { ChunkPosition(x: x, y: $0) }.first { position in
                    let ambients = Self.generator.tileAmbients(of: position)
                    guard ambients != TileAmbients(uniform: ambients[0, 0]) else { return false }
                    let content = Self.generator.simulationChunkContent(at: position)
                    return isStatic(content) && startsAtRest(content, ambients)
                        && content.cells.filter { $0 != .empty }.count > 2_048
                }
            }
            try assertRests(XCTUnwrap(found, "border \(boundary)/\(boundary + 1)"), isStatic: true,
                            "border \(boundary)/\(boundary + 1)")
        }
    }

    // MARK: - Water and ice between levels

    /// A shaft of rock walls through the border of levels 4 and 5, eight cells wide.
    func testWaterFallingIntoTheFrozenLevelCoolsThere() throws {
        let column = 100
        let depth = StreamedWorldGenerator.bandSpacing * 4
        let rows = (-(depth + 512) / 64 - 1)...(-depth / 64)
        var simulation = try Simulation(seed: Self.seed, streamingWorldRect: StreamedWorld.worldChunks, workers: 1)
        simulation.ambientField = .streamedBands(Self.generator)
        for y in rows {
            let position = ChunkPosition(x: column, y: y)
            let cells = (0..<SimulationGrid.cellCount).map { index -> Material in
                (28..<36).contains(index % 64) && !(y == rows.lowerBound && index / 64 < 4) ? .empty : .solid
            }
            try simulation.installResidentChunk(
                ChunkSnapshot(position: position, cells: cells,
                              thermalStates: Self.generator.tileAmbients(of: position).startStates(of: cells)),
                externallyModified: false)
        }
        let top = rows.upperBound * 64 + 63
        for x in 28..<36 {
            let cell = CellPosition(x: column * 64 + x, y: top)
            simulation.set(.water, at: cell)
            XCTAssertEqual(try simulation.thermalState(at: cell).temperature, ThermalCellState.temperature(celsius: 12))
        }
        let region = ChunkRegion(x: column...column, y: rows)
        for _ in 0..<3_600 {
            try simulation.advance(activeChunks: region)
        }
        let floor = rows.lowerBound * 64 + 4
        for x in 28..<36 {
            let cell = CellPosition(x: column * 64 + x, y: floor)
            XCTAssertEqual(simulation.material(at: cell), .water, "\(x)")
            XCTAssertEqual(try simulation.thermalState(at: cell), ThermalCellState(temperature: Self.cold), "\(x)")
        }
        XCTAssertEqual(simulation.phaseChangeCounts.frozen, 0, "no ice touches it")
    }

    /// Rock chambers over both sides of the border of levels 4 and 5, each two
    /// chunks wide, with water, ice and lava in their start states.
    func testEveryWorkerCountPlaysTheSameTicksAcrossALevelBorder() throws {
        let depth = StreamedWorldGenerator.bandSpacing * 4
        let region = ChunkRegion(x: 100...101, y: (-(depth + 512) / 64 - 1)...(-depth / 64))
        func material(x: Int, y: Int) -> Material {
            guard (8..<120).contains(x), (8..<40).contains(y) else { return .solid }
            if y < 20 { return .water }
            if y < 24, x < 48 { return .ice }
            return (30..<34).contains(y) && x >= 100 ? .lava : .empty
        }
        var worlds = try [1, 4, 16, 64].map { workers in
            var simulation = try Simulation(seed: Self.seed, streamingWorldRect: StreamedWorld.worldChunks,
                                            workers: workers)
            simulation.ambientField = .streamedBands(Self.generator)
            for position in region.positions {
                let cells = (0..<SimulationGrid.cellCount).map { index in
                    material(x: (position.x - 100) * 64 + index % 64, y: index / 64)
                }
                try simulation.installResidentChunk(
                    ChunkSnapshot(position: position, cells: cells,
                                  thermalStates: Self.generator.tileAmbients(of: position).startStates(of: cells)),
                    externallyModified: false)
            }
            return (workers: workers, simulation: simulation)
        }
        for tick in 1...300 {
            for index in worlds.indices { try worlds[index].simulation.advance(activeChunks: region) }
            guard tick % 20 == 0 else { continue }
            let digest = worlds[0].simulation.snapshot.digest
            for world in worlds.dropFirst() {
                XCTAssertEqual(world.simulation.snapshot.digest, digest, "\(world.workers) workers, tick \(tick)")
            }
        }
        for world in worlds {
            XCTAssertEqual(world.simulation.phaseChangeCounts, worlds[0].simulation.phaseChangeCounts)
            XCTAssertGreaterThan(world.simulation.phaseChangeCounts.frozen, 0)
            XCTAssertGreaterThan(world.simulation.phaseChangeCounts.melted, 0)
        }
    }

    /// Ticks until one ice cell, carried in at -5 °C, melts: at the bottom of a
    /// pool of 11 x 6 water cells, or on bare rock.
    private func meltingTicks(level: Int, inPool: Bool) throws -> Int {
        var simulation = Simulation(seed: 1)
        simulation.ambientField = .uniform(CaveBiomeRoster.ambientTemperature(forLevel: level))
        for y in 9...16 {
            for x in 4...16 {
                let isWall = y == 9 || x == 4 || x == 16
                simulation.set(isWall ? .solid : inPool && y < 16 ? .water : .empty, at: CellPosition(x: x, y: y))
            }
        }
        simulation.set(.ice, at: CellPosition(x: 10, y: 10), thermal: ThermalCellState(temperature: Self.cold))
        for tick in 1...20_000 {
            try simulation.advance()
            if simulation.phaseChangeCounts.melted == 1 { return tick }
        }
        XCTFail("no melting in level \(level)")
        return .max
    }

    func testIceInAPoolMeltsFasterInTheHotLevel() throws {
        let hot = try meltingTicks(level: 7, inPool: true)
        let mild = try meltingTicks(level: 1, inPool: true)
        print("ice melting ticks, level 7 / 1: pool \(hot) / \(mild), bare rock",
              try meltingTicks(level: 7, inPool: false), "/", try meltingTicks(level: 1, inPool: false))
        XCTAssertLessThan(hot, mild)
    }

    func testIceStaysIceInTheFrozenLevel() throws {
        var simulation = Simulation(seed: 1)
        simulation.ambientField = .uniform(CaveBiomeRoster.ambientTemperature(forLevel: 5))
        for x in 4...16 {
            simulation.set(.solid, at: CellPosition(x: x, y: 9))
            simulation.set(x == 4 || x == 16 ? .solid : .ice, at: CellPosition(x: x, y: 10))
        }
        for _ in 0..<1_200 {
            try simulation.advance()
        }
        XCTAssertEqual(simulation.materialCounts(in: ThermalTestRegion(x: 0...63, y: 0...63))[.ice], 11)
        XCTAssertEqual(simulation.thermalExchangeCounts, ThermalExchangeCounts())
    }

    // MARK: - Save and load

    private static let savedLevels = [4, 5, 7]

    func testALoadedCaveRunGoesOnLikeTheOneSaved() throws {
        let codec = SaveCodec()
        for level in Self.savedLevels {
            var run = try CaveRun(seed: Self.seed, level: level)
            for _ in 0..<60 {
                try run.simulation.advance()
            }
            let wandRuntimes = run.wands.indices.map { index in
                WandController(wand: run.wands[index], manaPool: ManaPool(), seed: run.seed,
                               wandIndex: index).saveRuntimeState()
            }
            let state = try XCTUnwrap(run.makeSaveState(wandRuntime: wandRuntimes))
            let restored = try CaveRun.restore(from: codec.decodeRun(codec.encodeRun(state)))
            var loadedInPlace = run.simulation
            try loadedInPlace.loadRunSaveState(state)
            var loaded = [restored.simulation, loadedInPlace]
            for _ in 0..<200 {
                try run.simulation.advance()
                for index in loaded.indices {
                    try loaded[index].advance()
                }
            }
            for simulation in loaded {
                XCTAssertEqual(simulation.ambientTemperature(at: CellPosition(x: 10, y: 10)),
                               CaveBiomeRoster.ambientTemperature(forLevel: level))
                XCTAssertEqual(simulation.snapshot.digest, run.simulation.snapshot.digest, "level \(level)")
            }
        }
    }

    /// The simulation's own save holds no motion, so its world is one at rest but
    /// for the heat: water that ice freezes, or ice that melts in a rock pit.
    func testALoadedSimulationKeepsItsAmbientField() throws {
        for level in Self.savedLevels {
            var simulation = Simulation(seed: 1)
            simulation.ambientField = .uniform(CaveBiomeRoster.ambientTemperature(forLevel: level))
            for x in 9...12 {
                for y in 9...10 {
                    let isWall = y == 9 || x == 9 || x == 12
                    simulation.set(isWall ? .solid : x == 10 ? .ice : .water, at: CellPosition(x: x, y: y))
                }
            }
            for _ in 0..<60 {
                try simulation.advance()
            }
            let bytes = try simulation.encodedCaveRun(
                digest: simulation.snapshot.digest, characterPosition: CellPosition(x: 0, y: 0),
                characterGrounded: true, characterVerticalVelocity: 0, characterVerticalRemainder: 0)
            var loaded = simulation
            try loaded.loadCaveRun(from: bytes)
            XCTAssertNotEqual(simulation.thermalExchangeCounts, ThermalExchangeCounts(), "level \(level)")
            for _ in 0..<200 {
                try simulation.advance()
                try loaded.advance()
            }
            XCTAssertEqual(loaded.snapshot.digest, simulation.snapshot.digest, "level \(level)")
        }
    }

    private func reload(_ run: StreamedRun) throws -> StreamedRun {
        let codec = StreamedRunCodec()
        var loaded = try codec.decode(codec.encode(run, wands: .streamedRunStart(seed: run.seed)), workers: 1).run
        loaded.testDisableCreatures()
        return loaded
    }

    func testALoadedStreamedRunGoesOnLikeTheOneSaved() throws {
        for level in Self.savedLevels {
            var camera = StreamedRunCamera()
            var run = try StreamedRun(seed: Self.seed, start: .gallery(band: level - 1), workers: 1) {
                camera.residency(focus: $0)
            }
            run.testDisableCreatures()
            for _ in 0..<60 {
                try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            }
            var loaded = try reload(run)
            XCTAssertEqual(loaded.snapshot.digest, run.snapshot.digest, "level \(level)")
            var loadedCamera = camera
            for _ in 0..<200 {
                try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
                try loaded.advance(horizontal: 0, jump: false) { loadedCamera.residency(focus: $0) }
            }
            XCTAssertEqual(loaded.snapshot.digest, run.snapshot.digest, "level \(level)")
        }
    }

    /// A changed chunk that left the view and came back holds what it held, and
    /// the world goes on like one whose store went through a save in between.
    func testAnEvictedChunkComesBackWithItsTemperatures() throws {
        for level in Self.savedLevels {
            let start = try StreamedRun.startPosition(.gallery(band: level - 1), generator: Self.generator)
            let away = CellPosition(x: start.x > 8_000 ? start.x - 4_000 : start.x + 4_000, y: start.y)
            var world = try StreamedWorld(seed: Self.seed)
            _ = try world.recenter(on: start)
            // Lava enclosed in rock heats it, so the chunk holds temperatures of its own.
            for y in -14 ... -8 {
                for x in -4...4 {
                    let isRim = y == -14 || y == -8 || abs(x) == 4
                    try world.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: start.x + x, y: start.y + y),
                                                        material: isRim ? .solid : .lava))
                }
            }
            for _ in 0..<60 {
                _ = try world.advance(focus: start)
            }
            let position = try XCTUnwrap(world.residentChunks.sorted { ($0.y, $0.x) < ($1.y, $1.x) }.first { chunk in
                guard let content = world.simulation.residentChunkContent(at: chunk) else { return false }
                return content.thermalStates != Self.generator.tileAmbients(of: chunk).startStates(of: content.cells)
                    && world.isExternallyModified(chunk)
            }, "level \(level)")
            let before = try XCTUnwrap(world.simulation.residentChunkContent(at: position))
            _ = try world.recenter(on: away)
            XCTAssertNil(world.simulation.residentChunkContent(at: position))
            let resident = world.residentChunks.sorted { ($0.y, $0.x) < ($1.y, $1.x) }.map { chunk in
                (position: chunk, externallyModified: world.isExternallyModified(chunk),
                 content: world.simulation.residentChunkContent(at: chunk)
                    ?? ChunkSnapshot(position: chunk,
                                     cells: [Material](repeating: .empty, count: SimulationGrid.cellCount)))
            }
            var restored = try StreamedWorld(
                restoringSeed: Self.seed, workers: 1, tick: world.snapshot.tick,
                randomState: world.simulation.currentRandomState,
                resident: resident.map { ($0.position, $0.externallyModified, Optional($0.content)) },
                commands: [], store: world.store, focus: away)
            _ = try world.recenter(on: start)
            _ = try restored.recenter(on: start)
            let after = try XCTUnwrap(world.simulation.residentChunkContent(at: position))
            XCTAssertEqual(after.cells, before.cells, "level \(level)")
            XCTAssertEqual(after.thermalStates, before.thermalStates, "level \(level)")
            for _ in 0..<200 {
                _ = try world.advance(focus: start)
                _ = try restored.advance(focus: start)
            }
            XCTAssertEqual(restored.snapshot.digest, world.snapshot.digest, "level \(level)")
        }
    }
}

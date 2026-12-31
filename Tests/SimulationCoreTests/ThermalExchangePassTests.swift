import XCTest
@testable import SimulationCore

/// The heat exchange pass on its own, without the material passes that
/// `Simulation.advance` runs around it.
final class ThermalExchangePassTests: XCTestCase {
    private static func state(_ celsius: Int, latentHeat: Int16 = 0, burnElapsed: UInt16 = 0) -> ThermalCellState {
        ThermalCellState(temperature: ThermalCellState.temperature(celsius: celsius), latentHeat: latentHeat,
                         burnElapsed: burnElapsed)
    }

    /// The cells of the model script: water and rock at 20 °C, ice at -20 °C,
    /// fresh lava, steam at 100 °C.
    private static let modelCells: [Character: (Material, ThermalCellState)] = [
        "w": (.water, .zero), "i": (.ice, state(-20)), "l": (.lava, state(1_100)),
        "s": (.steam, state(100)), "#": (.solid, .zero),
    ]

    private func box(_ rows: [String], atX x: Int, y: Int) -> (simulation: Simulation, region: ThermalTestRegion) {
        var simulation = Simulation(seed: 1)
        for (rowIndex, row) in rows.enumerated() {
            for (column, character) in row.enumerated() {
                let (material, state) = Self.modelCells[character]!
                simulation.set(material, at: CellPosition(x: x + column, y: y + rowIndex), thermal: state)
            }
        }
        return (simulation, ThermalTestRegion(x: x...(x + rows[0].count - 1), y: y...(y + rows.count - 1)))
    }

    // MARK: Melting without a touch of fire or lava

    /// A permafrost cell in the middle of a block of `material` that starts at
    /// `celsius` and cools to its surroundings: the turns until the cell is water,
    /// nil when it holds for `limit` turns.
    private func turnsUntilPermafrostMelts(inside material: Material, at celsius: Int, limit: Int) -> Int? {
        var simulation = Simulation(seed: 1)
        let center = CellPosition(x: 12, y: 12)
        for y in 6...18 {
            for x in 6...18 {
                simulation.set(material, at: CellPosition(x: x, y: y), thermal: Self.state(celsius))
            }
        }
        simulation.set(.permafrost, at: center, thermal: .zero)
        for turn in 0..<limit {
            simulation.runThermalExchange(ticks: UInt64(turn * 4)..<UInt64(turn * 4 + 4))
            if simulation.material(at: center) == .water { return turn + 1 }
        }
        return nil
    }

    /// Fresh lava crust has 700 °C.
    func testHotWaterMeltsPermafrostFasterThanFreshCrust() throws {
        let inWater = try XCTUnwrap(turnsUntilPermafrostMelts(inside: .water, at: 95, limit: 1_000))
        let inCrust = try XCTUnwrap(turnsUntilPermafrostMelts(inside: .solid, at: 700, limit: 1_000))
        XCTAssertLessThan(inWater, inCrust)
    }

    func testPermafrostHoldsInRockBelowItsMeltingPoint() {
        XCTAssertNil(turnsUntilPermafrostMelts(inside: .solid, at: 55, limit: 1_000))
    }

    // MARK: Energy

    /// Every mix of the materials with a phase edge, plus rock and fuel, in boxes
    /// across the corner of four chunks.
    func testClosedBoxesKeepTheirEnergy() {
        var random = SplitMix64(seed: DailySeed.seed(for: Date()))
        let kinds: [(material: Material, celsius: ClosedRange<Int>)] = [
            (.ice, -100...0), (.water, -5...100), (.steam, 101...400), (.lava, 701...1_100),
            (.permafrost, -20...59), (.solid, -50...900), (.oil, 0...800),
        ]
        let region = ThermalTestRegion(x: -4...3, y: -4...3)
        var phaseChanges = 0
        for mask in 1..<(1 << kinds.count) {
            let present = kinds.indices.filter { mask & (1 << $0) != 0 }.map { kinds[$0] }
            var simulation = Simulation(seed: 1)
            for cell in region.positions {
                let kind = present[random.nextInt(in: 0...present.count - 1)]
                simulation.set(kind.material, at: cell, thermal: Self.state(random.nextInt(in: kind.celsius)))
            }
            let energy = simulation.thermalEnergy(in: region)
            simulation.runThermalExchange(ticks: 0..<1_000, exchangesWithAmbient: false)
            XCTAssertEqual(simulation.thermalEnergy(in: region), energy, "\(present.map(\.material))")
            XCTAssertNil(simulation.materialCounts(in: region)[.empty])
            XCTAssertEqual(simulation.allocatedChunkCount, 4)
            phaseChanges += simulation.thermalExchangeCounts.phaseChanges
        }
        XCTAssertGreaterThan(phaseChanges, 1_000)
    }

    func testModelScriptsMixedBoxKeepsItsEnergy() {
        var (simulation, region) = box(["wsliww", "#lwiis", "sswwll"], atX: 29, y: 30)
        let energy = simulation.thermalEnergy(in: region)
        simulation.runThermalExchange(ticks: 0..<1_000, exchangesWithAmbient: false)
        XCTAssertEqual(simulation.thermalEnergy(in: region), energy)
    }

    func testOneIceInMuchWaterMelts() {
        var (simulation, region) = box(["wwwwww", "wwiwww", "wwwwww", "wwwwww"], atX: 29, y: 30)
        let energy = simulation.thermalEnergy(in: region)
        simulation.runThermalExchange(ticks: 0..<4_000, exchangesWithAmbient: false)
        XCTAssertEqual(simulation.materialCounts(in: region), [.water: 24])
        XCTAssertEqual(simulation.thermalEnergy(in: region), energy)
    }

    func testOneWaterInMuchIceFreezes() {
        var (simulation, region) = box(["iiiiii", "iiwiii", "iiiiii", "iiiiii"], atX: 29, y: 30)
        let energy = simulation.thermalEnergy(in: region)
        simulation.runThermalExchange(ticks: 0..<4_000, exchangesWithAmbient: false)
        XCTAssertEqual(simulation.materialCounts(in: region), [.ice: 24])
        XCTAssertEqual(simulation.thermalEnergy(in: region), energy)
    }

    // MARK: Rest

    func testAWorldAtAmbientVisitsNothing() {
        var simulation = Simulation(seed: 1)
        for x in -70..<70 {
            for y in -4..<4 {
                simulation.set(Material.allCases[abs(x + y * 3) % Material.allCases.count],
                               at: CellPosition(x: x, y: y), thermal: ThermalCellState(burnElapsed: 500))
            }
        }
        simulation.runThermalExchange(ticks: 0..<8)
        XCTAssertEqual(simulation.thermalExchangeCounts, ThermalExchangeCounts())
    }

    func testAWarmWorldComesToRest() {
        var simulation = Simulation(seed: 1)
        let region = ThermalTestRegion(x: 28...35, y: 28...35)
        for cell in region.positions { simulation.set(.solid, at: cell, thermal: Self.state(60)) }
        simulation.runThermalExchange(ticks: 0..<4_000)
        for cell in region.positions { XCTAssertEqual(simulation.thermalUnchecked(at: cell), .zero) }
        XCTAssertEqual(simulation.warmTileRows(at: ChunkPosition(x: 0, y: 0)), WarmTileRows())
        let counts = simulation.thermalExchangeCounts
        XCTAssertGreaterThan(counts.ambientExchanges, 0)
        simulation.runThermalExchange(ticks: 4_000..<4_100)
        XCTAssertEqual(simulation.thermalExchangeCounts, counts)
    }

    func testBitsOfRowsAtRestCostOneScan() {
        var simulation = Simulation(seed: 1)
        let origin = ChunkPosition(x: 0, y: 0)
        simulation.set(.solid, at: CellPosition(x: 3, y: 3))
        var rows = WarmTileRows()
        rows[0, 0] = .max
        simulation.setWarmTileRowsForTesting(rows, at: origin)
        simulation.runThermalExchange(ticks: 0..<8)
        XCTAssertEqual(simulation.thermalExchangeCounts.tilesScanned, 1)
        XCTAssertEqual(simulation.thermalExchangeCounts.tilesVisited, 0)
        XCTAssertEqual(simulation.warmTileRows(at: origin), WarmTileRows())
    }

    func testNeedlessBitsChangeNoCell() {
        let (exact, region) = box(["wsliww", "#lwiis", "sswwll"], atX: 61, y: 62)
        var plain = exact
        var marked = exact
        var all = WarmTileRows()
        for row in 0...1 { for column in 0...1 { all[column, row] = .max } }
        for tick in 0..<UInt64(400) {
            for x in 0...1 { for y in 0...1 { marked.setWarmTileRowsForTesting(all, at: ChunkPosition(x: x, y: y)) } }
            plain.runThermalExchangePass(tick: tick, workerCount: 1)
            marked.runThermalExchangePass(tick: tick, workerCount: 1)
        }
        for cell in region.positions {
            XCTAssertEqual(marked.material(at: cell), plain.material(at: cell))
            XCTAssertEqual(marked.thermalUnchecked(at: cell), plain.thermalUnchecked(at: cell))
        }
        XCTAssertEqual(marked.thermalExchangeCounts.exchanges, plain.thermalExchangeCounts.exchanges)
    }

    // MARK: Caps

    private let tile = ThermalTestRegion(x: 0...31, y: 0...31)

    /// 1,984 pairs with a difference in one tile: at most 512 move in a turn,
    /// and the rest move later.
    func testExchangesPastTheCapHappenLater() {
        var simulation = Simulation(seed: 1)
        for cell in tile.positions {
            simulation.set(.solid, at: cell, thermal: ThermalCellState(temperature: (cell.x + cell.y) & 1 == 0 ? 800 : 0))
        }
        let energy = simulation.thermalEnergy(in: tile)
        simulation.runThermalExchange(ticks: 0..<1, exchangesWithAmbient: false)
        XCTAssertEqual(simulation.thermalExchangeCounts.exchanges, 512)
        XCTAssertEqual(simulation.thermalExchangeCounts.exchangeCapHits, 1)
        simulation.runThermalExchange(ticks: 1..<16, exchangesWithAmbient: false)
        for y in tile.y {
            XCTAssertTrue(tile.x.contains { ![0, 800].contains(simulation.thermalUnchecked(at: CellPosition(x: $0, y: y)).temperature) },
                          "row \(y) had no exchange in four turns")
        }
        simulation.runThermalExchange(ticks: 16..<8_000, exchangesWithAmbient: false)
        let settled = simulation.thermalExchangeCounts
        simulation.runThermalExchange(ticks: 8_000..<8_016, exchangesWithAmbient: false)
        XCTAssertEqual(simulation.thermalExchangeCounts.exchanges, settled.exchanges)
        XCTAssertLessThanOrEqual(settled.exchanges, settled.tilesVisited * 512)
        for cell in tile.positions {
            XCTAssertEqual(Int(simulation.thermalUnchecked(at: cell).temperature), 400, accuracy: 100)
        }
        XCTAssertEqual(simulation.thermalEnergy(in: tile), energy)
    }

    /// 512 ice cells one energy unit short of melting, between water at 20 °C.
    func testPhaseChangesPastTheCapHappenLater() {
        var simulation = Simulation(seed: 1)
        for cell in tile.positions {
            let isIce = (cell.x + cell.y) & 1 == 0
            simulation.set(isIce ? .ice : .water, at: cell, thermal: isIce ? Self.state(0, latentHeat: 1_279) : .zero)
        }
        let energy = simulation.thermalEnergy(in: tile)
        simulation.runThermalExchange(ticks: 0..<1, exchangesWithAmbient: false)
        XCTAssertEqual(simulation.thermalExchangeCounts.phaseChanges, 128)
        XCTAssertEqual(simulation.thermalExchangeCounts.phaseChangeCapHits, 1)
        XCTAssertEqual(simulation.phaseChangeCounts.melted, 128)
        XCTAssertEqual(simulation.thermalEnergy(in: tile), energy)
        simulation.runThermalExchange(ticks: 1..<100, exchangesWithAmbient: false)
        XCTAssertEqual(simulation.phaseChangeCounts.melted, 512)
        XCTAssertEqual(simulation.materialCounts(in: tile), [.water: 1_024])
        XCTAssertEqual(simulation.thermalEnergy(in: tile), energy)
    }

    /// Every turn goes once through all 32 rows, and every block of eight rows
    /// comes first, in both directions, so the caps starve no row.
    func testRowOrderCoversEveryRowAndRotates() {
        var starts: Set<Int> = []
        for turn in 0..<UInt64(8) {
            let order = (0..<32).map { ThermalExchangeRules.row(atStep: $0, turn: turn) }
            XCTAssertEqual(order.sorted(), Array(0..<32))
            XCTAssertEqual(Set(order.prefix(8)), Set(Int(turn & 3) * 8..<Int(turn & 3) * 8 + 8))
            starts.insert(order[0])
        }
        XCTAssertEqual(starts, [0, 7, 8, 15, 16, 23, 24, 31])
    }

    // MARK: Workers

    func testEveryWorkerCountGivesTheSameWorld() {
        var random = SplitMix64(seed: DailySeed.seed(for: Date()))
        var start = Simulation(seed: 1)
        let region = ThermalTestRegion(x: -96...95, y: -96...95)
        for cell in region.positions where random.nextInt(in: 0...3) != 0 {
            let material = Material.allCases[random.nextInt(in: 1...Material.allCases.count - 1)]
            start.set(material, at: cell, thermal: ThermalCellState(
                temperature: material.properties.thermal.startTemperature ?? Int16(random.nextInt(in: -400...3_000))))
        }
        var expected: Simulation?
        for workerCount in [1, 4, 16, 64] {
            var simulation = start
            simulation.runThermalExchange(ticks: 0..<200, workerCount: workerCount)
            guard let first = expected else {
                expected = simulation
                XCTAssertGreaterThan(simulation.thermalExchangeCounts.phaseChanges, 100)
                XCTAssertGreaterThan(simulation.thermalExchangeCounts.exchangeCapHits, 0)
                continue
            }
            XCTAssertEqual(simulation.thermalExchangeCounts, first.thermalExchangeCounts, "\(workerCount) workers")
            XCTAssertEqual(simulation.phaseChangeCounts, first.phaseChangeCounts)
            XCTAssertEqual(simulation.snapshot.digest, first.snapshot.digest)
            let differing = region.positions.filter {
                simulation.material(at: $0) != first.material(at: $0)
                    || simulation.thermalUnchecked(at: $0) != first.thermalUnchecked(at: $0)
            }
            XCTAssertEqual(differing.count, 0, "\(workerCount) workers: \(differing.prefix(3))")
            for x in -2...1 {
                for y in -2...1 {
                    let position = ChunkPosition(x: x, y: y)
                    XCTAssertEqual(simulation.warmTileRows(at: position), first.warmTileRows(at: position))
                }
            }
        }
    }

    // MARK: Chunk edges

    func testHeatCrossesEveryChunkEdgeBothWays() {
        for offset in [0, -128] {
            for (warm, cold) in [((63, 10), (64, 10)), ((64, 10), (63, 10)), ((10, 63), (10, 64)), ((10, 64), (10, 63)),
                                 ((31, 10), (32, 10)), ((10, 32), (10, 31))] {
                let warmCell = CellPosition(x: warm.0 + offset, y: warm.1 + offset)
                let coldCell = CellPosition(x: cold.0 + offset, y: cold.1 + offset)
                var simulation = Simulation(seed: 1)
                simulation.set(.water, at: warmCell, thermal: ThermalCellState(temperature: 800))
                simulation.set(.water, at: coldCell)
                simulation.runThermalExchange(ticks: 0..<4, exchangesWithAmbient: false)
                XCTAssertEqual(simulation.thermalUnchecked(at: warmCell).temperature, 768, "\(warm) to \(cold)")
                XCTAssertEqual(simulation.thermalUnchecked(at: coldCell).temperature, 32, "\(warm) to \(cold)")
            }
        }
    }

    /// A warm cell in the corner of its chunk warms the neighbours in both others.
    func testACornerCellWarmsBothNeighbourChunks() {
        var simulation = Simulation(seed: 1)
        simulation.set(.water, at: CellPosition(x: 63, y: 63), thermal: ThermalCellState(temperature: 800))
        simulation.set(.water, at: CellPosition(x: 64, y: 63))
        simulation.set(.water, at: CellPosition(x: 63, y: 64))
        simulation.runThermalExchange(ticks: 0..<4, exchangesWithAmbient: false)
        XCTAssertEqual(simulation.thermalUnchecked(at: CellPosition(x: 64, y: 63)).temperature, 32)
        XCTAssertEqual(simulation.thermalUnchecked(at: CellPosition(x: 63, y: 64)).temperature, 32)
    }

    /// An ice cell at a chunk edge takes one unit a turn through each face to
    /// air. A missing chunk behind the edge is no air: it insulates and stays missing.
    func testAMissingChunkInsulatesAndIsNotCreated() {
        let cell = CellPosition(x: 63, y: 10)
        for (hasNeighbour, gain) in [(false, 3), (true, 4)] {
            var simulation = Simulation(seed: 1)
            simulation.set(.ice, at: cell, thermal: Self.state(-20))
            if hasNeighbour { simulation.set(.solid, at: CellPosition(x: 100, y: 40)) }
            let chunkCount = simulation.allocatedChunkCount
            simulation.runThermalExchange(ticks: 0..<4)
            XCTAssertEqual(Int(simulation.thermalUnchecked(at: cell).temperature), -640 + gain)
            XCTAssertEqual(simulation.allocatedChunkCount, chunkCount)
        }
    }

    func testInactiveChunksInsulateAndAreNotWritten() {
        var simulation = Simulation(seed: 1)
        let active = CellPosition(x: 63, y: 10)
        let inactive = CellPosition(x: 64, y: 10)
        let farInactive = CellPosition(x: 66, y: 10)
        simulation.set(.water, at: active, thermal: ThermalCellState(temperature: 800))
        simulation.set(.water, at: inactive)
        simulation.set(.solid, at: farInactive, thermal: Self.state(90))
        simulation.runThermalExchange(ticks: 0..<40, activeChunks: ChunkRegion(x: 0...0, y: 0...0),
                                      exchangesWithAmbient: false)
        XCTAssertEqual(simulation.thermalUnchecked(at: active).temperature, 800)
        XCTAssertEqual(simulation.thermalUnchecked(at: inactive), .zero)
        XCTAssertEqual(simulation.thermalUnchecked(at: farInactive), Self.state(90))
        XCTAssertEqual(simulation.thermalExchangeCounts.tilesVisited, 0)
    }

    /// Whether a neighbour chunk is entered is settled before the turn: heat that
    /// reaches the edge during a turn crosses it in a later one.
    func testHeatReachingAChunkEdgeCrossesItInALaterTurn() {
        var simulation = Simulation(seed: 1)
        simulation.set(.water, at: CellPosition(x: 62, y: 10), thermal: Self.state(90))
        for x in [63, 64] { simulation.set(.water, at: CellPosition(x: x, y: 10)) }
        let beyond = CellPosition(x: 64, y: 10)
        simulation.runThermalExchange(ticks: 0..<4, exchangesWithAmbient: false)
        XCTAssertGreaterThan(simulation.thermalUnchecked(at: CellPosition(x: 63, y: 10)).temperature, 0)
        XCTAssertEqual(simulation.thermalUnchecked(at: beyond), .zero)
        simulation.runThermalExchange(ticks: 4..<8, exchangesWithAmbient: false)
        XCTAssertGreaterThan(simulation.thermalUnchecked(at: beyond).temperature, 0)
    }

    // MARK: Effects on the rest of the simulation

    func testTheBurnAgeStaysUntouched() {
        var simulation = Simulation(seed: 1)
        let region = ThermalTestRegion(x: 28...35, y: 28...35)
        for cell in region.positions {
            simulation.set([.ice, .water, .lava, .solid][(cell.x * 3 + cell.y) & 3], at: cell,
                           thermal: Self.state([-20, 20, 1_100, 90][(cell.x * 3 + cell.y) & 3],
                                               burnElapsed: UInt16(cell.x * 100 + cell.y)))
        }
        simulation.runThermalExchange(ticks: 0..<800)
        XCTAssertGreaterThan(simulation.thermalExchangeCounts.phaseChanges, 0)
        for cell in region.positions {
            XCTAssertEqual(simulation.thermalUnchecked(at: cell).burnElapsed, UInt16(cell.x * 100 + cell.y))
        }
    }

    /// A chunk whose temperatures alone changed is published again, and no
    /// movement rule is woken for it.
    func testAnExchangePublishesItsChunkWithoutWakingIt() throws {
        var simulation = Simulation(seed: 1)
        let position = ChunkPosition(x: 0, y: 0)
        simulation.set(.solid, at: CellPosition(x: 5, y: 5), thermal: Self.state(90))
        for _ in 0..<3 { try simulation.advance() }
        XCTAssertNil(simulation.currentDirtyRect(at: position))
        _ = simulation.takeDirtyChunks()
        simulation.runThermalExchange(ticks: 0..<4)
        XCTAssertEqual(simulation.takeDirtyChunks(), [position])
        XCTAssertNil(simulation.currentDirtyRect(at: position))
    }

    /// Ice that melts in the pass is water to every later rule: its old motion is
    /// gone and it falls on the next ticks.
    func testAPhaseChangeUpdatesMotionAndMovement() throws {
        let position = ChunkPosition(x: 0, y: 0)
        let ice = 20 * 64 + 10
        var cells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
        var thermalStates = [ThermalCellState](repeating: .zero, count: SimulationGrid.cellCount)
        var motion = [Int32](repeating: 0, count: SimulationGrid.cellCount)
        cells[ice] = .ice
        thermalStates[ice] = Self.state(0, latentHeat: 1_279)
        motion[ice] = 40
        var simulation = Simulation(seed: 1, tick: 0, randomState: 1, worldRect: Simulation(seed: 1).worldRect,
                                    chunksWithMotion: [position: (cells, thermalStates, motion, motion)], commands: [:])
        let cell = CellPosition(x: 10, y: 20)
        simulation.runThermalExchange(ticks: 0..<4)
        XCTAssertEqual(simulation.material(at: cell), .water)
        XCTAssertEqual(simulation.phaseChangeCounts.melted, 1)
        let chunk = try XCTUnwrap(simulation.snapshot.chunks.all[position])
        XCTAssertEqual(chunk.velocityYQ8[ice], 0)
        XCTAssertEqual(chunk.travelRemainderQ8[ice], 0)
        for _ in 0..<8 { try simulation.advance() }
        XCTAssertEqual(simulation.material(at: cell), .empty)
    }

    func testAValueCopyIsNotTouched() {
        let (original, region) = box(["wsliww", "#lwiis", "sswwll"], atX: 29, y: 30)
        let digest = original.snapshot.digest
        var copy = original
        copy.runThermalExchange(ticks: 0..<100, workerCount: 4)
        XCTAssertNotEqual(copy.snapshot.digest, digest)
        XCTAssertEqual(original.snapshot.digest, digest)
        XCTAssertEqual(original.thermalExchangeCounts, ThermalExchangeCounts())
        var second = copy
        second.runThermalExchange(ticks: 100..<200)
        copy.runThermalExchange(ticks: 100..<200)
        XCTAssertEqual(copy.thermalEnergy(in: region), second.thermalEnergy(in: region))
        XCTAssertEqual(copy.snapshot.digest, second.snapshot.digest)
    }

    /// Rock takes no material turn, so a game tick does to it what the pass alone does.
    func testAdvanceRunsThePassOnceATick() throws {
        var advanced = Simulation(seed: 1)
        let region = ThermalTestRegion(x: 28...35, y: 4...7)
        for cell in region.positions { advanced.set(.solid, at: cell, thermal: Self.state(cell.x < 32 ? 90 : 20)) }
        var passOnly = advanced
        for tick in 1...20 as ClosedRange<UInt64> {
            try advanced.advance()
            passOnly.runThermalExchange(ticks: tick..<(tick + 1))
            for cell in region.positions {
                XCTAssertEqual(advanced.thermalUnchecked(at: cell), passOnly.thermalUnchecked(at: cell),
                               "tick \(tick) \(cell)")
            }
            XCTAssertEqual(advanced.thermalExchangeCounts, passOnly.thermalExchangeCounts, "tick \(tick)")
        }
        XCTAssertGreaterThan(advanced.thermalUnchecked(at: CellPosition(x: 32, y: 5)).temperature, 0)
    }
}

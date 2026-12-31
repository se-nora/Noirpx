import XCTest
@testable import SimulationCore

/// What a contact reaction takes from one cell it gives to another. Energy comes
/// from nowhere only where a flame or a burning cell is the source, and where
/// lava writes a new flame.
final class ContactEnergyLedgerTests: XCTestCase {
    private typealias Cell = (material: Material, state: ThermalCellState)

    private let source = CellPosition(x: 0, y: 0)
    private let right = CellPosition(x: 1, y: 0)
    private let farRight = CellPosition(x: 2, y: 0)
    private let up = CellPosition(x: 0, y: 1)

    // MARK: - One reaction at a time

    /// The cells around `source`; every other cell is cold rock.
    private struct Scene {
        var cells: [CellPosition: Cell]

        subscript(position: CellPosition) -> Cell { cells[position] ?? (.solid, .zero) }

        func energy(at position: CellPosition) -> Int {
            ThermalPhase.energy(of: self[position].material, state: self[position].state)
        }

        var energy: Int { cells.keys.reduce(0) { $0 + energy(at: $1) } }

        /// The material turn of the cell at `source`, applied as the material pass does.
        mutating func takeTurn(at source: CellPosition) -> MaterialAction {
            let before = self
            let behavior = MaterialBehavior.forMaterial(before[source].material)
            let destinations = behavior.destinations(source: source, direction: 1, canVisit: { _ in true },
                                                     material: { before[$0].material })
            let secondary = behavior.secondaryDestinations(source: source, direction: 1, canVisit: { _ in true },
                                                           material: { before[$0].material })
            let action = behavior.resolve(
                source: source, current: before[source].material, destinations: destinations, direction: 1,
                maximumY: 100, canVisit: { _ in true }, material: { before[$0].material }, moved: .empty,
                secondary: secondary, thermal: { before[$0].state })
            for (position, material) in action.writes {
                cells[position] = (material, MaterialBehavior.forMaterial(material).initialThermalState(ambient: 0))
            }
            for (from, to) in action.thermalTransfers { cells[to]?.state = before[from].state }
            for write in action.thermalWrites + [action.restingThermalWrite].compactMap({ $0 }) {
                let material = self[write.0].material
                cells[write.0] = (material, write.1 ?? MaterialBehavior.forMaterial(material).initialThermalState(ambient: 0))
            }
            if let write = action.ambientThermalWrite { cells[write.0]?.state = write.1 }
            return action
        }
    }

    private func start(_ material: Material) -> Cell {
        (material, MaterialBehavior.forMaterial(material).initialThermalState(ambient: 0))
    }

    func testLavaPaysForEveryBoilUpToItsHardening() {
        for celsius in [-5, 20, 60, 99] {
            var scene = Scene(cells: [source: start(.lava)])
            var boils = 0
            while scene[source].material == .lava, boils < 100 {
                scene.cells[right] = (.water, ThermalCellState(temperature: ThermalCellState.temperature(celsius: celsius)))
                let before = scene.energy
                let action = scene.takeTurn(at: source)
                XCTAssertEqual(action.phaseChange, .quenched)
                XCTAssertEqual(scene[right].material, .steam)
                XCTAssertEqual(scene.energy, before, "boil \(boils) of water at \(celsius) °C")
                boils += 1
            }
            XCTAssertEqual(scene[source].material, .solid, "water at \(celsius) °C")
        }
    }

    func testLavaPaysForTheHeatOfAFlammable() {
        for fuel in [Material.oil, .blood, .pitch, .corpse, .coal, .wood] {
            var scene = Scene(cells: [source: start(.lava), right: start(fuel)])
            let before = scene.energy
            let lava = scene.energy(at: source)
            _ = scene.takeTurn(at: source)
            XCTAssertEqual(scene.energy, before, "\(fuel)")
            XCTAssertEqual(scene.energy(at: source), lava - ContactHeat.gift, "\(fuel)")
        }
    }

    func testLavaPaysTheBoilPriceForAWetFlammable() {
        for fuel in [Material.oil, .coal, .wood] {
            var scene = Scene(cells: [source: start(.lava), right: start(fuel), farRight: start(.water)])
            let before = scene.energy
            let lava = scene.energy(at: source)
            _ = scene.takeTurn(at: source)
            XCTAssertEqual(scene[farRight].material, .steam, "\(fuel)")
            XCTAssertEqual(scene[right].state, .zero, "\(fuel) keeps its heat")
            XCTAssertEqual(scene.energy, before, "\(fuel)")
            XCTAssertEqual(scene.energy(at: source), lava - ThermalCellState.waterBoilPrice, "\(fuel)")
        }
    }

    /// Two flammable neighbours touch the same water: the lava boils it once, for
    /// the first of them, and warms the second.
    func testLavaBoilsWaterSharedByTwoFlammablesOnce() {
        let shared = CellPosition(x: 1, y: 1)
        for fuel in [Material.oil, .coal, .wood] {
            var scene = Scene(cells: [source: start(.lava), right: start(fuel), up: start(fuel), shared: start(.water)])
            let before = scene.energy
            let lava = scene.energy(at: source)
            let action = scene.takeTurn(at: source)
            XCTAssertEqual(scene[shared].material, .steam, "\(fuel)")
            XCTAssertEqual(action.writes.filter { $0.0 == shared }.count, 1, "\(fuel)")
            XCTAssertEqual(scene.energy, before, "\(fuel)")
            XCTAssertEqual(scene.energy(at: source), lava - ThermalCellState.waterBoilPrice - ContactHeat.gift, "\(fuel)")
        }
    }

    /// Fire written into empty neighbours is a source: the lava pays nothing for it.
    func testFireLavaWritesIsFree() {
        var scene = Scene(cells: [source: start(.lava), up: (.empty, .zero)])
        let lava = scene.energy(at: source)
        _ = scene.takeTurn(at: source)
        XCTAssertEqual(scene[up].material, .fire)
        XCTAssertEqual(scene.energy(at: source), lava)
    }

    /// A flame boils four cells and is spent. The fourth costs it 40 e it does not
    /// have, which vanishes with it.
    func testAFlamePaysForFourBoils() {
        var scene = Scene(cells: [source: (.fire, .flame(fireElapsed: 0))])
        for boil in 1...4 {
            XCTAssertEqual(scene[source].material, .fire, "before boil \(boil)")
            scene.cells[right] = start(.water)
            let before = scene.energy
            let action = scene.takeTurn(at: source)
            XCTAssertEqual(action.phaseChange, .quenched)
            XCTAssertEqual(scene[right].material, .steam)
            if boil < 4 {
                XCTAssertEqual(scene.energy, before, "boil \(boil)")
            } else {
                XCTAssertEqual(scene.energy, before + 40)
            }
        }
        XCTAssertEqual(scene[source].material, .empty)
    }

    /// The gift of a flame to a flammable is free.
    func testAFlameGivesToAFlammableForFree() {
        var scene = Scene(cells: [source: (.fire, .flame(fireElapsed: 5)), right: start(.wood)])
        let before = scene.energy
        _ = scene.takeTurn(at: source)
        XCTAssertEqual(scene.energy, before + ContactHeat.gift)
        XCTAssertEqual(scene[source].state.temperature, ThermalCellState.temperature(celsius: 770))
    }

    /// Burning fuel boils one cell from its own heat. Combustion adds only what is
    /// missing to end at 20 °C.
    func testBurningFuelBoilsWaterFromItsOwnHeat() {
        for fuel in [Material.oil, .blood, .pitch, .corpse, .coal, .wood] {
            let threshold = Int(fuel.properties.combustion!.ignitionThreshold)
            for units in [threshold, threshold + 40, 300] {
                var scene = Scene(cells: [source: (fuel, ThermalCellState(ignitionUnits: units, isBurning: true)),
                                          right: start(.water)])
                let before = scene.energy
                let added = max(0, ThermalCellState.waterBoilPrice - units * ContactHeat.unit)
                let action = scene.takeTurn(at: source)
                XCTAssertEqual(action.phaseChange, .quenched, "\(fuel) \(units)")
                XCTAssertEqual(scene[right].material, .steam, "\(fuel) \(units)")
                XCTAssertFalse(scene[source].state.isBurning, "\(fuel) \(units)")
                XCTAssertLessThan(scene[source].state.ignitionUnits, threshold, "\(fuel) \(units)")
                XCTAssertGreaterThanOrEqual(scene[source].state.temperature, 0, "\(fuel) \(units)")
                XCTAssertEqual(scene.energy, before + added, "\(fuel) \(units)")
            }
        }
    }

    /// Hot fuel that does not burn has no source: it boils only what it can pay.
    func testHotUnlitFuelBoilsOnlyWhatItCanPay() {
        let price = ThermalCellState.waterBoilPrice
        for (stored, boils) in [(price - 1, false), (price, true), (price + 500, true)] {
            var scene = Scene(cells: [source: (.wood, ThermalCellState(temperature: Int16(stored))),
                                      right: start(.water)])
            let before = scene.energy
            _ = scene.takeTurn(at: source)
            XCTAssertEqual(scene[right].material, boils ? .steam : .water, "\(stored) e")
            XCTAssertEqual(scene.energy, before, "\(stored) e")
        }
    }

    /// Ice and permafrost that touch lava or fire melt on their own turn; the
    /// neighbour pays, flames included.
    func testMeltingByTouchIsPaidByTheHotCell() {
        for frozen in [Material.ice, .permafrost] {
            for hot in [Material.lava, .fire] {
                var scene = Scene(cells: [source: start(frozen), right: start(hot)])
                let before = scene.energy
                let action = scene.takeTurn(at: source)
                XCTAssertEqual(action.phaseChange, .melted, "\(frozen) \(hot)")
                XCTAssertNotEqual(scene[source].material, frozen, "\(frozen) \(hot)")
                XCTAssertEqual(scene[right].material, hot)
                XCTAssertEqual(scene.energy, before, "\(frozen) \(hot)")
            }
        }
    }

    /// Melting one ice cell and boiling its water costs 5250 e of the 30100 e of
    /// fresh lava: five ice cells leave it molten, the sixth hardens it.
    func testTheSixthIceCellHardensFreshLava() {
        var scene = Scene(cells: [source: start(.lava)])
        for ice in 1...6 {
            XCTAssertEqual(scene[source].material, .lava, "ice cell \(ice)")
            scene.cells[right] = start(.ice)
            let before = scene.energy
            _ = scene.takeTurn(at: right)
            XCTAssertEqual(scene[right].material, .water)
            _ = scene.takeTurn(at: source)
            XCTAssertEqual(scene[right].material, .steam)
            XCTAssertEqual(scene.energy, before)
        }
        XCTAssertEqual(scene[source].material, .solid)
    }

    /// The cooling of unlit fuel stops at 20 °C.
    func testUnlitFuelCoolsOneUnitATurnDownToAmbient() {
        for (temperature, expected) in [(100, 60), (40, 0), (25, 0), (0, 0), (-30, -30)] {
            var scene = Scene(cells: [source: (.oil, ThermalCellState(temperature: Int16(temperature)))])
            _ = scene.takeTurn(at: source)
            XCTAssertEqual(scene[source].state.temperature, Int16(expected), "from \(temperature)")
        }
    }

    // MARK: - In the world

    /// Lava with water, ice or permafrost in closed rock chambers without empty cells
    /// or ambient: no reaction, move or exchange changes the total.
    func testClosedChambersKeepTheirEnergyEveryTick() throws {
        var simulation = Simulation(seed: 7, schedule: try .phased(workers: 4))
        simulation.exchangesWithAmbient = false
        let region = ThermalTestRegion(x: 50...80, y: 50...80)
        for cell in region.positions { simulation.set(.solid, at: cell) }
        for (x, material) in [(54, Material.water), (62, .ice), (70, .permafrost)] {
            for y in 56...62 {
                for column in x...(x + 4) { simulation.set(material, at: CellPosition(x: column, y: y)) }
            }
            simulation.set(.lava, at: CellPosition(x: x + 2, y: 58))
        }
        let total = simulation.thermalEnergy(in: region)
        for tick in 1...600 {
            try simulation.advance()
            XCTAssertEqual(simulation.thermalEnergy(in: region), total, "tick \(tick)")
        }
        XCTAssertGreaterThan(simulation.phaseChangeCounts.quenched, 10)
        XCTAssertGreaterThan(simulation.phaseChangeCounts.melted, 5)
    }

    /// One ice cell on a lava pool boils away without hardening any of it.
    func testOneIceCellHardensNoLavaOfAPool() throws {
        var simulation = Simulation(seed: 1)
        for x in 9...21 { for y in 9...16 { simulation.set(.solid, at: CellPosition(x: x, y: y)) } }
        for x in 10...20 { for y in 10...13 { simulation.set(.lava, at: CellPosition(x: x, y: y)) } }
        for x in 10...20 { for y in 14...16 { simulation.set(.empty, at: CellPosition(x: x, y: y)) } }
        simulation.set(.ice, at: CellPosition(x: 15, y: 14))
        let pool = ThermalTestRegion(x: 10...20, y: 10...13)
        for _ in 0..<60 { try simulation.advance() }
        XCTAssertEqual(simulation.phaseChangeCounts.melted, 1)
        XCTAssertEqual(simulation.phaseChangeCounts.quenched, 1)
        XCTAssertEqual(simulation.materialCounts(in: pool)[.lava], 44)
    }

    /// Painted steam at 250 °C beside wood, for as long as the steam lasts: wood
    /// lights at 320 °C and never gets there.
    func testSteamNeverLightsWood() throws {
        var simulation = Simulation(seed: 1)
        let chamber = ThermalTestRegion(x: 10...20, y: 10...20)
        for cell in ThermalTestRegion(x: 8...22, y: 8...22).positions { simulation.set(.wood, at: cell) }
        for cell in chamber.positions { simulation.set(.steam, at: cell) }
        var hottestWood = Int16.min
        var ticks = 0
        while simulation.materialCounts(in: chamber)[.steam, default: 0] > 0, ticks < 20_000 {
            try simulation.advance()
            ticks += 1
            guard ticks % 20 == 0 else { continue }
            for cell in ThermalTestRegion(x: 8...22, y: 8...22).positions where simulation.material(at: cell) == .wood {
                XCTAssertFalse(simulation.thermalUnchecked(at: cell).isBurning, "\(cell) tick \(ticks)")
                hottestWood = max(hottestWood, simulation.thermalUnchecked(at: cell).temperature)
            }
        }
        XCTAssertLessThan(ticks, 20_000, "the steam condensed")
        XCTAssertGreaterThan(hottestWood, 0, "the wood was warmed")
        XCTAssertLessThan(hottestWood, ThermalCellState.temperature(celsius: 250))
    }

    /// Wood walled in by rock on all sides has no open face and no loss of its own.
    /// The rock comes to rest around it; the last heat of the wood drains to the
    /// ambient, and no row is scanned any more.
    func testWarmWoodEnclosedInRockComesToRest() throws {
        for temperature: Int16 in [5, 7, 300, -7, -300] {
            var simulation = Simulation(seed: 1)
            let region = ThermalTestRegion(x: 4...12, y: 4...12)
            for cell in region.positions { simulation.set(.denseRock, at: cell) }
            let wood = CellPosition(x: 8, y: 8)
            simulation.set(.wood, at: wood, thermal: ThermalCellState(temperature: temperature))
            for _ in 0..<4_000 { try simulation.advance() }
            for cell in region.positions {
                XCTAssertEqual(simulation.thermalUnchecked(at: cell), .zero, "\(cell) from \(temperature)")
            }
            XCTAssertEqual(simulation.warmTileRows(at: ChunkPosition(x: 0, y: 0)), WarmTileRows(), "from \(temperature)")
        }
    }

    /// Permafrost has no loss of its own and twice the capacity of wood, so it
    /// passes nothing to the wood while it still holds more than wood would.
    func testPermafrostEnclosedInWoodComesToRest() throws {
        for temperature: Int16 in [3, 4, 7, 8, -4, -7, -8] {
            var simulation = Simulation(seed: 1)
            let region = ThermalTestRegion(x: 4...12, y: 4...12)
            for cell in region.positions { simulation.set(.denseRock, at: cell) }
            for cell in ThermalTestRegion(x: 7...9, y: 7...9).positions { simulation.set(.wood, at: cell) }
            simulation.set(.permafrost, at: CellPosition(x: 8, y: 8), thermal: ThermalCellState(temperature: temperature))
            for _ in 0..<4_000 { try simulation.advance() }
            for cell in region.positions {
                XCTAssertEqual(simulation.thermalUnchecked(at: cell), .zero, "\(cell) from \(temperature)")
            }
            XCTAssertEqual(simulation.warmTileRows(at: ChunkPosition(x: 0, y: 0)), WarmTileRows(), "from \(temperature)")
        }
    }

    /// A burning cell gives heat to the rock around it and none of it is its own.
    func testABurningCellLosesNothingToItsSurroundings() throws {
        var simulation = Simulation(seed: 1)
        for cell in ThermalTestRegion(x: 4...12, y: 4...12).positions { simulation.set(.denseRock, at: cell) }
        let coal = CellPosition(x: 8, y: 8)
        let start = ThermalCellState(ignitionUnits: 80, isBurning: true)
        simulation.set(.coal, at: coal, thermal: start)
        for _ in 0..<40 { try simulation.advance() }
        XCTAssertTrue(simulation.thermalUnchecked(at: coal).isBurning)
        XCTAssertEqual(simulation.thermalUnchecked(at: coal).temperature, start.temperature)
        XCTAssertGreaterThan(simulation.thermalUnchecked(at: CellPosition(x: 9, y: 8)).temperature, 0)
    }
}

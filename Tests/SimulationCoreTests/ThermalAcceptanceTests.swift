import XCTest
@testable import SimulationCore

/// The acceptance lines of the thermal model, each through `Simulation.advance`.
final class ThermalAcceptanceTests: XCTestCase {
    private func cell(_ x: Int, _ y: Int) -> CellPosition { CellPosition(x: x, y: y) }

    private func fill(_ simulation: inout Simulation, _ material: Material, _ region: ThermalTestRegion) {
        for position in region.positions { simulation.set(material, at: position) }
    }

    private func energy(_ simulation: Simulation, _ position: CellPosition) -> Int {
        ThermalPhase.energy(of: simulation.material(at: position), state: simulation.thermalUnchecked(at: position))
    }

    /// The most `ThermalExchangeRules` lets `neighbor` pass to `material` in one
    /// turn, however far apart their temperatures are.
    private func mostOneFacePasses(from neighbor: Material, to material: Material) -> Int {
        let rows = ThermalPropertyTable.rows
        return ThermalExchangeRules.pairTransfer(
            ThermalCellState(temperature: .max), rows[Int(neighbor.rawValue)], ambient: 0,
            ThermalCellState(temperature: .min), rows[Int(material.rawValue)], ambient: 0)
    }

    // MARK: - Conduction

    func testLavaBehindARockWallWarmsTheRockAndTheWaterAtABoundedRate() throws {
        var simulation = Simulation(seed: 1)
        simulation.exchangesWithAmbient = false
        fill(&simulation, .solid, ThermalTestRegion(x: 9...19, y: 9...16))
        let lava = ThermalTestRegion(x: 10...13, y: 10...15)
        fill(&simulation, .lava, lava)
        let water = ThermalTestRegion(x: 15...18, y: 10...15)
        fill(&simulation, .water, water)
        let wall = ThermalTestRegion(x: 14...14, y: 10...15)
        let watched = ThermalTestRegion(x: 9...19, y: 9...16).positions.filter { simulation.material(at: $0) != .lava }
        let faces = [(1, 0), (-1, 0), (0, 1), (0, -1)]
        let wallEnergy = simulation.thermalEnergy(in: wall)
        let waterEnergy = simulation.thermalEnergy(in: water)
        var before = watched.map { energy(simulation, $0) }
        var waterBefore = waterEnergy
        // Heat enters the water pocket only through the faces on its edge.
        let edgeFaces = 2 * (water.x.count + water.y.count)
        // The lava is the hottest thing here and every face of its edge is on rock,
        // so this is the tightest bound: the difference there saturates the rate.
        let lavaFaces = 2 * (lava.x.count + lava.y.count)
        var lavaBefore = simulation.thermalEnergy(in: lava)
        for tick in 1...600 {
            try simulation.advance()
            let after = watched.map { energy(simulation, $0) }
            for (index, position) in watched.enumerated() where after[index] > before[index] {
                let material = simulation.material(at: position)
                let bound = faces.reduce(0) {
                    $0 + mostOneFacePasses(from: simulation.material(at: cell(position.x + $1.0, position.y + $1.1)),
                                           to: material)
                }
                XCTAssertLessThanOrEqual(after[index] - before[index], bound, "\(material) \(position) tick \(tick)")
            }
            let waterNow = simulation.thermalEnergy(in: water)
            XCTAssertLessThanOrEqual(waterNow - waterBefore,
                                     edgeFaces * mostOneFacePasses(from: .solid, to: .water), "water, tick \(tick)")
            let lavaNow = simulation.thermalEnergy(in: lava)
            XCTAssertLessThanOrEqual(lavaBefore - lavaNow,
                                     lavaFaces * mostOneFacePasses(from: .lava, to: .solid), "lava, tick \(tick)")
            lavaBefore = lavaNow
            before = after
            waterBefore = waterNow
        }
        XCTAssertGreaterThan(simulation.thermalEnergy(in: wall), wallEnergy, "the wall warmed")
        XCTAssertGreaterThan(simulation.thermalEnergy(in: water), waterEnergy, "the water warmed")
        XCTAssertEqual(simulation.materialCounts(in: water)[.water], water.positions.count)
    }

    /// A frozen cave with the surroundings switched off: the rock holds no heat
    /// above 0 °C, so only the lava below can melt the ice.
    func testLavaUnderARockFloorMeltsTheIceOnItWithoutTouchingIt() throws {
        func melted(source: Material) throws -> Int {
            var simulation = Simulation(seed: 1)
            simulation.ambientField = .uniform(ThermalCellState.temperature(celsius: -5))
            simulation.exchangesWithAmbient = false
            fill(&simulation, .solid, ThermalTestRegion(x: 9...19, y: 9...16))
            fill(&simulation, source, ThermalTestRegion(x: 10...18, y: 10...12))
            let ice = ThermalTestRegion(x: 13...15, y: 14...14)
            fill(&simulation, .ice, ice)
            var ticks = 0
            while simulation.materialCounts(in: ice)[.ice, default: 0] > 0, ticks < 12_000 {
                try simulation.advance()
                ticks += 1
                XCTAssertEqual(simulation.materialCounts(in: ThermalTestRegion(x: 9...19, y: 13...16))[.fire], nil)
                XCTAssertEqual(simulation.materialCounts(in: ThermalTestRegion(x: 9...19, y: 13...16))[.lava], nil)
            }
            return ice.positions.count - simulation.materialCounts(in: ice)[.ice, default: 0]
        }
        XCTAssertEqual(try melted(source: .lava), 3)
        XCTAssertEqual(try melted(source: .solid), 0, "without the lava the ice stays")
    }

    /// The surroundings stay switched on here, as in play: a cave at -5 °C never
    /// melts ice, so the lava does it, by contact.
    func testLavaTouchingIceMeltsItInAFrozenCave() throws {
        func iceLeft(over source: Material) throws -> Int {
            var simulation = Simulation(seed: 1)
            simulation.ambientField = .uniform(ThermalCellState.temperature(celsius: -5))
            fill(&simulation, .solid, ThermalTestRegion(x: 9...13, y: 9...14))
            fill(&simulation, source, ThermalTestRegion(x: 10...12, y: 10...10))
            fill(&simulation, .ice, ThermalTestRegion(x: 10...12, y: 11...11))
            fill(&simulation, .empty, ThermalTestRegion(x: 10...12, y: 12...13))
            for _ in 1...120 { try simulation.advance() }
            return simulation.materialCounts(in: ThermalTestRegion(x: 9...13, y: 9...14))[.ice, default: 0]
        }
        XCTAssertEqual(try iceLeft(over: .lava), 0)
        XCTAssertEqual(try iceLeft(over: .solid), 3, "without the lava the ice stays")
    }

    // MARK: - Cooling

    func testSteamInACoolRockChamberCondenses() throws {
        var simulation = Simulation(seed: 1)
        fill(&simulation, .solid, ThermalTestRegion(x: 9...16, y: 9...16))
        let chamber = ThermalTestRegion(x: 10...15, y: 10...15)
        fill(&simulation, .steam, chamber)
        var ticks = 0
        while simulation.materialCounts(in: chamber)[.steam, default: 0] > 0, ticks < 20_000 {
            try simulation.advance()
            ticks += 1
        }
        XCTAssertEqual(simulation.materialCounts(in: chamber)[.water], chamber.positions.count, "after \(ticks)")
        XCTAssertEqual(simulation.phaseChangeCounts.condensed, chamber.positions.count)
    }

    func testLavaWithNoWaterNearHardensByCoolingInLevelOne() throws {
        try skipUnlessSlowTier()
        try assertLavaHardensByCooling(level: 1)
    }

    func testLavaWithNoWaterNearHardensByCoolingInLevelFive() throws {
        try skipUnlessSlowTier()
        try assertLavaHardensByCooling(level: 5)
    }

    private func assertLavaHardensByCooling(level: Int) throws {
        var simulation = Simulation(seed: 1)
        simulation.ambientField = .uniform(CaveBiomeRoster.ambientTemperature(forLevel: level))
        fill(&simulation, .solid, ThermalTestRegion(x: 9...11, y: 9...11))
        simulation.set(.lava, at: cell(10, 10))
        // Its own loss and four rock faces are all the ways heat can leave.
        let mostATurn = Int(ThermalPropertyTable.rows[Int(Material.lava.rawValue)].ambientLoss)
            + 4 * mostOneFacePasses(from: .lava, to: .solid)
        let fewestTicks = (ThermalCellState.freshLavaEnergy / mostATurn - 1) * ThermalExchangeRules.ticksPerTurn
        var ticks = 0
        while simulation.material(at: cell(10, 10)) == .lava, ticks < 60_000 {
            try simulation.advance()
            ticks += 1
        }
        XCTAssertEqual(simulation.material(at: cell(10, 10)), .solid, "after \(ticks)")
        XCTAssertGreaterThanOrEqual(ticks, fewestTicks)
        XCTAssertEqual(simulation.phaseChangeCounts.hardened, 1)
        XCTAssertEqual(simulation.phaseChangeCounts.quenched, 0)
    }

    // MARK: - Conservation

    /// Every mix of these in a closed rock box, all boxes in one world.
    func testClosedBoxesOfEveryMixKeepTheirEnergyEveryTick() throws {
        try skipUnlessSlowTier()
        let materials: [Material] = [.ice, .water, .steam, .lava, .solid, .wood]
        var simulation = Simulation(seed: 11, schedule: try .phased(workers: 4))
        simulation.exchangesWithAmbient = false
        let region = ThermalTestRegion(x: 0...90, y: 0...63)
        fill(&simulation, .solid, region)
        var random = SplitMix64(seed: 11)
        for mask in 1..<(1 << materials.count) {
            let mix = materials.indices.filter { mask & (1 << $0) != 0 }.map { materials[$0] }
            let originX = 1 + ((mask - 1) % 9) * 10
            let originY = 1 + ((mask - 1) / 9) * 9
            // Lava lights the wood it touches, and fire is a source of heat: a rock
            // column keeps the two apart.
            let apart = mix.contains(.lava) && mix.contains(.wood)
            for y in originY..<(originY + 8) {
                for x in originX..<(originX + 9) {
                    var choice = mix
                    if apart {
                        if x == originX + 4 { continue }
                        choice = mix.filter { $0 != (x < originX + 4 ? .wood : .lava) }
                    }
                    simulation.set(choice[random.nextInt(in: 0...(choice.count - 1))], at: cell(x, y))
                }
            }
        }
        XCTAssertNil(simulation.materialCounts(in: region)[.empty])
        let total = simulation.thermalEnergy(in: region)
        for tick in 1...1_000 {
            try simulation.advance()
            guard simulation.thermalEnergy(in: region) == total else {
                return XCTFail("tick \(tick): \(simulation.thermalEnergy(in: region) - total) e")
            }
            if tick % 50 == 0 {
                XCTAssertNil(simulation.materialCounts(in: region)[.fire], "tick \(tick)")
                XCTAssertFalse(region.positions.contains { simulation.thermalUnchecked(at: $0).isBurning },
                               "tick \(tick)")
            }
        }
        XCTAssertGreaterThan(simulation.phaseChangeCounts.quenched, 20)
        XCTAssertGreaterThan(simulation.phaseChangeCounts.melted, 20)
    }

    // MARK: - Ice and water

    private func closedPool(_ material: Material, with other: Material) throws -> Simulation {
        var simulation = Simulation(seed: 1)
        simulation.exchangesWithAmbient = false
        fill(&simulation, .solid, ThermalTestRegion(x: 9...16, y: 9...14))
        fill(&simulation, material, ThermalTestRegion(x: 10...15, y: 10...13))
        simulation.set(other, at: cell(12, 11))
        for _ in 0..<4_000 { try simulation.advance() }
        return simulation
    }

    func testOneIceCellInMuchWarmWaterMeltsAndFreezesNothing() throws {
        let simulation = try closedPool(.water, with: .ice)
        XCTAssertEqual(simulation.materialCounts(in: ThermalTestRegion(x: 10...15, y: 10...13))[.water], 24)
        XCTAssertEqual(simulation.phaseChangeCounts.melted, 1)
        XCTAssertEqual(simulation.phaseChangeCounts.frozen, 0)
    }

    func testMuchColdIceFreezesALittleWater() throws {
        let simulation = try closedPool(.ice, with: .water)
        XCTAssertGreaterThanOrEqual(simulation.phaseChangeCounts.frozen, 1)
        XCTAssertEqual(simulation.materialCounts(in: ThermalTestRegion(x: 10...15, y: 10...13))[.ice], 24)
    }

    // MARK: - Ice on lava

    private let lavaPool = ThermalTestRegion(x: 10...20, y: 10...13)

    func testOneIceCellOnALavaPoolHardensNothingAndEndsAsWaterOrSteam() throws {
        var simulation = Simulation(seed: 1)
        fill(&simulation, .solid, ThermalTestRegion(x: 9...21, y: 9...17))
        fill(&simulation, .lava, lavaPool)
        fill(&simulation, .empty, ThermalTestRegion(x: 10...20, y: 14...16))
        simulation.set(.ice, at: cell(15, 14))
        for tick in 1...3_600 {
            try simulation.advance()
            guard simulation.phaseChangeCounts.hardened == 0 else {
                return XCTFail("hardened at tick \(tick), quenched \(simulation.phaseChangeCounts.quenched)")
            }
        }
        let counts = simulation.materialCounts(in: ThermalTestRegion(x: 10...20, y: 10...16))
        XCTAssertEqual(counts[.ice, default: 0], 0)
        XCTAssertEqual(counts[.lava], 44)
        XCTAssertEqual(counts[.water, default: 0] + counts[.steam, default: 0], 1, "\(counts)")
    }

    /// Conservation in closed boxes makes the lava's loss the others' gain, so the
    /// cells that hardened cannot be more than that gain pays for. A cell hardened
    /// by a boil counts as `quenched`, so the rock left behind is what is counted.
    func testEnoughIceHardensLavaAndNoMoreThanItsHeatPaysFor() throws {
        var simulation = Simulation(seed: 1)
        simulation.exchangesWithAmbient = false
        let boxes = [ThermalTestRegion(x: 9...17, y: 9...17), ThermalTestRegion(x: 19...27, y: 9...17)]
        let lava = [cell(13, 10), cell(23, 10)]
        for (box, pool) in zip(boxes, lava) {
            fill(&simulation, .solid, box)
            fill(&simulation, .ice, ThermalTestRegion(x: (box.x.lowerBound + 1)...(box.x.upperBound - 1),
                                                      y: 10...16))
            simulation.set(.lava, at: pool)
        }
        let others = boxes.flatMap(\.positions).filter { !lava.contains($0) }
        let othersBefore = others.reduce(0) { $0 + energy(simulation, $1) }
        let lavaBefore = lava.reduce(0) { $0 + energy(simulation, $1) }
        for _ in 0..<1_200 { try simulation.advance() }
        let taken = others.reduce(0) { $0 + energy(simulation, $1) } - othersBefore
        let given = lavaBefore - lava.reduce(0) { $0 + energy(simulation, $1) }
        let hardened = lava.filter { simulation.materialCounts(in: ThermalTestRegion(x: $0.x...$0.x, y: $0.y...$0.y))[.solid] == 1 }.count
        XCTAssertEqual(given, taken)
        XCTAssertEqual(hardened, 2)
        XCTAssertLessThanOrEqual(hardened * ThermalCellState.freshLavaEnergy, taken)
    }

    // MARK: - Slime and magic liquid

    /// The cells that changed each tick, recorded by running this scene on the
    /// simulation from before temperatures replaced `heat`.
    private static let slimeAndMagicLiquidSequence = [
        "1: 26,15 sand",
        "2: 25,15 sand",
        "3: 25,15 water; 14,17 slime; 15,17 slime; 16,17 slime; 14,18 empty; 15,18 empty; 16,18 empty",
        "4: 25,15 oil",
        "5: 26,15 water",
        "6: 26,15 oil; 14,16 slime; 15,16 slime; 16,16 slime; 14,17 empty; 15,17 empty; 16,17 empty",
        "7: 26,15 pitch",
        "8: 25,14 oil; 25,15 empty; 26,15 fire",
        "9: 14,15 slime; 15,15 slime; 16,15 slime; 14,16 empty; 15,16 empty; 16,16 empty",
        "12: 14,14 slime; 15,14 slime; 16,14 slime; 14,15 empty; 15,15 empty; 16,15 empty",
        "15: 14,13 slime; 15,13 slime; 16,13 slime; 14,14 empty; 15,14 empty; 16,14 empty",
        "18: 14,12 slime; 15,12 slime; 16,12 slime; 14,13 empty; 15,13 empty; 16,13 empty",
        "21: 14,11 slime; 15,11 slime; 16,11 slime; 14,12 empty; 15,12 empty; 16,12 empty",
        "24: 13,11 slime; 15,11 empty; 16,11 empty; 17,11 slime",
        "27: 12,11 slime; 14,11 empty; 16,11 slime; 17,11 empty",
        "30: 11,11 slime; 12,11 empty; 13,11 empty; 14,11 slime; 15,11 slime; 16,11 empty",
        "33: 11,11 empty; 12,11 slime; 13,11 slime; 15,11 empty",
        "36: 11,11 slime; 13,11 empty; 14,11 empty; 15,11 slime",
        "39: 12,11 empty; 13,11 slime; 15,11 empty; 16,11 slime",
        "40: 26,15 empty",
        "42: 11,11 empty; 12,11 slime; 13,11 empty; 14,11 slime; 15,11 slime; 16,11 empty",
        "45: 12,11 empty; 13,11 slime; 15,11 empty; 16,11 slime",
        "48: 12,11 slime; 14,11 empty; 16,11 empty; 17,11 slime",
        "51: 11,11 slime; 12,11 empty; 13,11 empty; 14,11 slime; 17,11 empty; 18,11 slime",
        "54: 11,11 empty; 12,11 slime; 14,11 empty; 15,11 slime; 17,11 slime; 18,11 empty",
        "57: 11,11 slime; 12,11 empty; 14,11 slime; 15,11 empty; 16,11 slime; 17,11 empty",
        "60: 11,11 empty; 12,11 slime; 13,11 slime; 14,11 empty; 15,11 slime; 16,11 empty; 25,14 empty",
        "63: 11,11 slime; 12,11 empty; 13,11 empty; 14,11 slime; 15,11 empty; 16,11 slime",
        "66: 11,11 empty; 12,11 slime; 14,11 empty; 15,11 slime; 16,11 empty; 17,11 slime",
        "69: 12,11 empty; 13,11 slime; 14,11 slime; 15,11 empty; 16,11 slime; 17,11 empty",
        "72: 12,11 slime; 13,11 empty; 14,11 empty; 15,11 slime; 16,11 empty; 17,11 slime",
        "75: 12,11 empty; 13,11 slime; 14,11 slime; 15,11 empty; 17,11 empty; 18,11 slime",
        "78: 12,11 slime; 14,11 empty; 18,11 empty; 19,11 slime",
        "81: 11,11 slime; 13,11 empty; 18,11 slime; 19,11 empty",
        "84: 12,11 empty; 13,11 slime; 17,11 slime; 18,11 empty",
        "87: 11,11 empty; 12,11 slime; 13,11 empty; 14,11 slime; 16,11 slime; 17,11 empty",
        "90: 11,11 slime; 12,11 empty; 13,11 slime; 14,11 empty; 15,11 slime; 16,11 empty",
    ]

    func testSlimeAndMagicLiquidMoveAndTransformAsBefore() throws {
        var simulation = Simulation(seed: 1)
        for x in 10...30 {
            for y in 10...21 {
                simulation.set((11...19).contains(x) && (11...20).contains(y) ? .empty : .solid, at: cell(x, y))
            }
        }
        for x in 14...16 { simulation.set(.slime, at: cell(x, 18)) }
        simulation.set(.magicLiquid, at: cell(25, 14))
        let cells = ThermalTestRegion(x: 10...30, y: 10...21).positions
        var before = cells.map { simulation.material(at: $0) }
        var sequence: [String] = []
        for tick in 1...90 {
            try simulation.advance()
            let after = cells.map { simulation.material(at: $0) }
            let changes = cells.indices.filter { after[$0] != before[$0] }
                .map { "\(cells[$0].x),\(cells[$0].y) \(after[$0])" }
            if !changes.isEmpty { sequence.append("\(tick): " + changes.joined(separator: "; ")) }
            before = after
        }
        XCTAssertEqual(sequence, Self.slimeAndMagicLiquidSequence)
    }

    // MARK: - Rest

    func testAWorldAtRestInEveryAmbientChangesNothing() throws {
        for celsius in [20, 12, -5, 35] {
            let ambient = ThermalCellState.temperature(celsius: celsius)
            var simulation = Simulation(seed: 1)
            simulation.ambientField = .uniform(ambient)
            let region = ThermalTestRegion(x: 8...56, y: 8...40)
            fill(&simulation, .solid, ThermalTestRegion(x: 9...55, y: 9...39))
            fill(&simulation, .water, ThermalTestRegion(x: 12...30, y: 12...20))
            fill(&simulation, .wood, ThermalTestRegion(x: 34...40, y: 12...20))
            fill(&simulation, .empty, ThermalTestRegion(x: 12...40, y: 26...34))
            // Ice is at rest only below 0 °C, and water beside it would freeze there.
            if celsius < 0 { fill(&simulation, .ice, ThermalTestRegion(x: 44...50, y: 12...20)) }
            let materials = region.positions.map { simulation.material(at: $0) }
            let states = region.positions.map { simulation.thermalUnchecked(at: $0) }
            for tick in 1...600 {
                try simulation.advance()
                XCTAssertEqual(simulation.thermalExchangeCounts, ThermalExchangeCounts(), "\(celsius) tick \(tick)")
            }
            XCTAssertEqual(region.positions.map { simulation.material(at: $0) }, materials, "\(celsius)")
            XCTAssertEqual(region.positions.map { simulation.thermalUnchecked(at: $0) }, states, "\(celsius)")
        }
    }
}

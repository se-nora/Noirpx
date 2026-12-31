import XCTest
@testable import SimulationCore

final class LiquidDensityTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }
    private let frozen = ChunkRegion(x: 100...100, y: 100...100)

    private func setup(_ entries: [(Material, Int, Int)]) throws -> Simulation {
        var s = Simulation(seed: 123)
        for (material, x, y) in entries {
            try s.enqueue(SimulationCommand(tick: 1, position: p(x, y), material: material))
        }
        try s.advance(activeChunks: frozen)
        return s
    }

    func testSharedCandidatesAndDisplacementPolicy() {
        let source = p(0, 1), below = p(0, 0), side = p(1, 1)
        func material(_ position: CellPosition) -> Material {
            position == below || position == side ? .oil : .empty
        }
        let water = MaterialBehavior.water.destinations(source: source, direction: 1,
                                                        canVisit: { _ in true }, material: material)
        let sand = MaterialBehavior.sand.destinations(source: source, direction: 1,
                                                      canVisit: { _ in true }, material: material)
        let oil = MaterialBehavior.oil.destinations(source: source, direction: 1,
                                                    canVisit: { _ in true }, material: material)
        XCTAssertTrue(water.contains(below))
        XCTAssertFalse(water.contains(side))
        XCTAssertTrue(sand.contains(below))
        XCTAssertFalse(oil.contains(below))
        XCTAssertFalse(water.contains(p(1, 0))) // occupied side blocks the diagonal
    }

    func testSandDisplacesHotAndBurningOilWithExactStateAndNoSecondTurn() throws {
        for state in [ThermalCellState(ignitionUnits: 21, fireElapsed: 7),
                      ThermalCellState(ignitionUnits: 80, isBurning: true, burnElapsed: 4, fireElapsed: 7)] {
            let entries: [(Material, Int, Int)] = [
                (.sand, 0, 1), (.oil, 0, 0), (.solid, -1, 0), (.solid, 1, 0),
                (.solid, -1, -1), (.solid, 0, -1), (.solid, 1, -1)
            ]
            var s = try setup(entries)
            try s.setThermalState(state, at: p(0, 0))
            let sandState = ThermalCellState(temperature: 400, fireElapsed: 3)
            try s.setThermalState(sandState, at: p(0, 1))
            let beforeS = s.snapshot
            try s.advance()
            var expected = state
            if expected.isBurning { expected.burnElapsed += 1 } else { expected.temperature -= 40 }
            XCTAssertEqual(try s.snapshot.material(at: p(0, 0)), .sand)
            XCTAssertEqual(try s.snapshot.material(at: p(0, 1)), .oil)
            XCTAssertEqual(try s.snapshot.thermalState(at: p(0, 1)), expected)
            // The sand kept its whole state; the same tick's exchange took a few steps of it.
            var sand = try s.snapshot.thermalState(at: p(0, 0))
            XCTAssertEqual(sand.temperature, sandState.temperature, accuracy: 5)
            sand.temperature = sandState.temperature
            sand.latentHeat = 0
            XCTAssertEqual(sand, sandState)
            XCTAssertEqual(try beforeS.thermalState(at: p(0, 0)), state)
        }
    }

    func testOilWaterCreatesSteamAndExtinguishesOil() throws {
        // Unlit oil boils water only when its own heat covers the 3010 e: 76 units do.
        for state in [ThermalCellState(ignitionUnits: 76), ThermalCellState(ignitionUnits: 80, isBurning: true)] {
            var s = try setup([(.water, 0, 1), (.oil, 0, 0),
                               (.solid, -1, 0), (.solid, 1, 0), (.solid, 0, -1)])
            try s.setThermalState(state, at: p(0, 0))
            try s.advance()
            // Oil + water creates steam at water position
            XCTAssertEqual(try s.snapshot.material(at: p(0, 1)), .steam)
            // Oil remains but is extinguished
            XCTAssertEqual(try s.snapshot.material(at: p(0, 0)), .oil)
            // Oil is out and keeps what the boil left it
            let oilThermal = try s.snapshot.thermalState(at: p(0, 0))
            XCTAssertFalse(oilThermal.isBurning)
            XCTAssertEqual(oilThermal.temperature, state.temperature - 3010, accuracy: 8)
            // The steam starts at 100 °C
            XCTAssertTrue(try s.snapshot.thermalState(at: p(0, 1)).isFreshlyBoiledSteam)
        }
    }

    func testWaterExtinguishesBurningOilAndKeepsItsBurnElapsed() throws {
        var s = try setup([(.water, 0, 16), (.oil, 0, 15),
                           (.solid, -1, 15), (.solid, 1, 15),
                           (.solid, -1, 14), (.solid, 0, 14), (.solid, 1, 14)])
        let burning = ThermalCellState(ignitionUnits: 80, isBurning: true, burnElapsed: 4)
        try s.setThermalState(burning, at: p(0, 15))
        let before = s.snapshot
        try s.advance()
        // Oil + water creates steam at water position (y=16)
        XCTAssertEqual(try s.snapshot.material(at: p(0, 16)), .steam)
        // Oil at y=15 goes out with the 190 e of its 3200 that the water did not cost
        let oilThermal = try s.snapshot.thermalState(at: p(0, 15))
        XCTAssertEqual(oilThermal.temperature, 190, accuracy: 8)
        XCTAssertFalse(oilThermal.isBurning)
        // burnElapsed is preserved for reignition
        XCTAssertEqual(oilThermal.burnElapsed, 4)
        // The steam starts at 100 °C
        XCTAssertTrue(try s.snapshot.thermalState(at: p(0, 16)).isFreshlyBoiledSteam)
        XCTAssertEqual(try before.thermalState(at: p(0, 15)), burning)
        try s.advance()
        // Steam cools and eventually condenses; oil stays at y=15 (blocked by solids below)
        XCTAssertEqual(try s.snapshot.material(at: p(0, 15)), .oil)
        // Oil remains extinguished but preserves burnElapsed for reignition
        let oilThermal2 = try s.snapshot.thermalState(at: p(0, 15))
        XCTAssertEqual(oilThermal2.temperature, 150, accuracy: 8)
        XCTAssertFalse(oilThermal2.isBurning)
        XCTAssertEqual(oilThermal2.burnElapsed, 4)
    }

    func testCrowdedDiagonalRejectsDisplacementWithoutRoom() {
        let source = p(0, 1), target = p(1, 0)
        func material(_ position: CellPosition) -> Material {
            if position == source { return .sand }
            if position == target { return .oil }
            if position == p(1, 1) || position == p(2, 0) || position == p(0, 0) { return .solid }
            return .empty
        }
        let action = MaterialBehavior.sand.resolve(
            source: source, current: .sand, destinations: [target], direction: 1,
            maximumY: 1, canVisit: { $0.x >= 0 && $0.y >= 0 && $0.y <= 1 },
            material: material, moved: .empty, secondary: [], thermal: { _ in .zero }, ambient: 0
        )
        XCTAssertTrue(action.writes.isEmpty)
        XCTAssertNil(MaterialMovement.displacedLiquidDestination(
            source: source, destination: target, direction: 1, maximumY: 1,
            canVisit: { $0.x >= 0 && $0.y >= 0 && $0.y <= 1 }, material: material,
            rng: { false }
        ))
    }

    func testNegativeChunkBoundaryAndFrozenDestination() throws {
        let entries: [(Material, Int, Int)] = [
            (.sand, -1, 0), (.oil, -1, -1), (.solid, -2, -1), (.solid, 0, -1),
            (.solid, -2, -2), (.solid, -1, -2), (.solid, 0, -2)
        ]
        var s = try setup(entries)
        try s.advance(activeChunks: .init(x: -1 ... -1, y: 0...0))
        XCTAssertEqual(try s.snapshot.material(at: p(-1, 0)), .sand)
        XCTAssertEqual(try s.snapshot.material(at: p(-1, -1)), .oil)
        try s.advance()
        XCTAssertEqual(try s.snapshot.material(at: p(-1, -1)), .sand)
        XCTAssertEqual(try s.snapshot.material(at: p(-1, 0)), .oil)
    }

    func testCompetingSandConservesOilAndSand() throws {
        let entries: [(Material, Int, Int)] = [
            (.sand, -1, 1), (.sand, 1, 1), (.oil, 0, 0),
            (.solid, -1, 0), (.solid, 1, 0), (.solid, -2, 0), (.solid, 2, 0),
            (.solid, -1, -1), (.solid, 0, -1), (.solid, 1, -1)
        ]
        var s = try setup(entries)
        try s.advance()
        XCTAssertEqual(try s.snapshot.material(at: p(0, 0)), .sand)
        XCTAssertEqual(try s.snapshot.material(at: p(0, 1)), .oil)
        let cells = s.snapshot.fullChunks.flatMap(\.cells)
        XCTAssertEqual(cells.filter { $0 == .sand }.count, 2)
        XCTAssertEqual(cells.filter { $0 == .oil }.count, 1)
    }

    func testLayeredBowlSettlesAndReplays() throws {
        var entries: [(Material, Int, Int)] = []
        for x in -5...5 { entries.append((.solid, x, -1)) }
        for y in 0...8 {
            entries.append((.solid, -5, y)); entries.append((.solid, 5, y))
        }
        for x in -3...3 {
            for y in 0...1 { entries.append((.oil, x, y)) }
            for y in 2...3 { entries.append((.water, x, y)) }
        }
        func run() throws -> SimulationSnapshot {
            var s = try setup(entries)
            for _ in 0..<90 {
                try s.advance()
            }
            return s.snapshot
        }
        let s = try run()
        let s2 = try run()
        XCTAssertEqual(s, s2)
        var waterY = 0, oilY = 0, waterCount = 0, oilCount = 0
        for x in -4...4 {
            for y in 0...8 {
                switch try s.material(at: p(x, y)) {
                case .water: waterCount += 1; waterY += y
                case .oil: oilCount += 1; oilY += y
                default: break
                }
            }
        }
        XCTAssertEqual(waterCount, 14); XCTAssertEqual(oilCount, 14)
        XCTAssertGreaterThan(oilY, waterY)
    }
}

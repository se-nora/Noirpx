import XCTest
@testable import SimulationCore

/// Slime and magic liquid count their turns in `turnCount`. Each is compared,
/// turn by turn, with a reference that counts them in `burnElapsed`, which
/// neither uses, without wrapping.
final class TurnCountTests: XCTestCase {
    /// Slime that counts its turns in `burnElapsed` and may move when the count is a
    /// multiple of its viscosity.
    private final class AgeCountingSlime: MovingBehavior, @unchecked Sendable {
        override func offsets(direction: Int) -> MoveOffsets {
            MaterialBehavior.slime.offsets(direction: direction)
        }

        override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                              direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                              material: (CellPosition) -> Material, moved: MovedTracker,
                              secondary: [CellPosition], thermal: (CellPosition) -> ThermalCellState,
                              ambient: Int16, rng: () -> Bool = { false }) -> MaterialAction {
            var state = thermal(source)
            state.burnElapsed += 1
            guard state.burnElapsed % UInt16(properties.viscosity) == 0 else {
                return MaterialAction(restingThermalWrite: (source, state))
            }
            var action = super.resolve(source: source, current: .slime, destinations: destinations,
                                       direction: direction, maximumY: maximumY, canVisit: canVisit,
                                       material: material, moved: moved, secondary: secondary,
                                       thermal: thermal, ambient: ambient, rng: rng)
            guard !action.moved.isEmpty else { return MaterialAction(restingThermalWrite: (source, state)) }
            for destination in action.moved { action.thermalWrites.append((destination, state)) }
            return action
        }
    }

    /// One acting cell in a small random world, driven through one behaviour.
    private struct SingleCellWorld {
        var cells: [CellPosition: Material]
        var source: CellPosition
        var state = ThermalCellState.zero

        mutating func turn(_ behavior: MaterialBehavior, _ material: Material, direction: Int) {
            let cells = self.cells, state = self.state
            let canVisit: (CellPosition) -> Bool = { cells[$0] != nil }
            let materialAt: (CellPosition) -> Material = { cells[$0] ?? .solid }
            let destinations = behavior.destinations(source: source, direction: direction,
                                                     canVisit: canVisit, material: materialAt)
            let action = behavior.resolve(source: source, current: material, destinations: destinations,
                                          direction: direction, maximumY: 24, canVisit: canVisit,
                                          material: materialAt, moved: .empty, secondary: [],
                                          thermal: { _ in state })
            for (position, written) in action.writes { self.cells[position] = written }
            let previous = source
            if self.cells[previous] != material,
               let destination = action.moved.first(where: { self.cells[$0] == material }) {
                source = destination
            }
            for (position, written) in action.thermalWrites where position == source { self.state = written ?? .zero }
            if let (position, written) = action.restingThermalWrite, position == source { self.state = written ?? .zero }
        }
    }

    private func randomWorld(_ random: inout SplitMix, material: Material, fill: [Material]) -> SingleCellWorld {
        var cells: [CellPosition: Material] = [:]
        for x in 0..<16 {
            for y in 0..<24 {
                cells[CellPosition(x: x, y: y)] = random.next() % 4 == 0
                    ? fill[Int(random.next() % UInt64(fill.count))] : .empty
            }
        }
        let source = CellPosition(x: 8, y: 22)
        cells[source] = material
        return SingleCellWorld(cells: cells, source: source)
    }

    private struct SplitMix {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var value = state
            value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
            value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
            return value ^ (value >> 31)
        }
    }

    func testSlimeMovesOnTheTurnsOfTheUnwrappedCount() {
        let reference = AgeCountingSlime(material: .slime)
        var moves = 0
        for seed in 0..<20 as Range<UInt64> {
            var random = SplitMix(state: seed)
            var actual = randomWorld(&random, material: .slime, fill: [.solid, .sand, .water])
            var expected = actual
            for turn in 1...150 {
                let direction = random.next() % 2 == 0 ? 1 : -1
                let before = actual.source
                actual.turn(MaterialBehavior.slime, .slime, direction: direction)
                expected.turn(reference, .slime, direction: direction)
                if actual.source != before { moves += 1 }
                XCTAssertEqual(actual.source, expected.source, "seed \(seed) turn \(turn)")
                XCTAssertEqual(actual.cells, expected.cells, "seed \(seed) turn \(turn)")
                XCTAssertEqual(Int(actual.state.turnCount), turn % Int(Material.slime.properties.viscosity))
                XCTAssertEqual(actual.state.temperature, 0, "the counter is not heat")
            }
        }
        XCTAssertGreaterThan(moves, 100)
    }

    /// Reference: the count grows by one on each turn that transforms a
    /// neighbour, and the liquid disappears when it reaches eight.
    func testMagicLiquidDisappearsOnItsEighthTransformation() {
        for seed in 0..<20 as Range<UInt64> {
            var random = SplitMix(state: seed)
            var world = randomWorld(&random, material: .magicLiquid, fill: [.solid])
            for x in 7...9 { for y in 21...23 where (x, y) != (8, 22) {
                world.cells[CellPosition(x: x, y: y)] = .solid
            } }
            var transformations = 0
            while world.cells[world.source] == .magicLiquid {
                let before = world.cells
                world.turn(MaterialBehavior.magicLiquid, .magicLiquid, direction: random.next() % 2 == 0 ? 1 : -1)
                transformations += 1
                XCTAssertNotEqual(world.cells, before, "eight solid neighbours always leave one to transform")
                XCTAssertEqual(world.cells[world.source], transformations >= 8 ? .empty : .magicLiquid)
                XCTAssertEqual(Int(world.state.turnCount), transformations >= 8 ? 0 : transformations)
                XCTAssertEqual(world.state.temperature, 0)
                guard transformations < 9 else { return XCTFail("still there after eight turns") }
            }
            XCTAssertEqual(transformations, 8)
        }
    }

    /// Nothing that magic liquid leaves as it is uses it up, alone or beside
    /// something that it transforms.
    func testMagicLiquidRestsAgainstWhatItCannotTransform() {
        let transformed: Set<Material> = [.solid, .sand, .water, .oil, .pitch, .fire, .steam]
        for neighbor in Material.allCases where !transformed.contains(neighbor) {
            var random = SplitMix(state: 1)
            var world = randomWorld(&random, material: .magicLiquid, fill: [neighbor])
            let source = world.source
            let around = (-1...1).flatMap { x in (-1...1).map { CellPosition(x: source.x + x, y: source.y + $0) } }
                .filter { $0 != source }
            for position in around { world.cells[position] = neighbor }
            let before = world.cells
            for _ in 0..<20 { world.turn(MaterialBehavior.magicLiquid, .magicLiquid, direction: 1) }
            XCTAssertEqual(world.cells, before, "\(neighbor)")
            XCTAssertEqual(world.state.turnCount, 0, "\(neighbor)")

            world.cells[around[0]] = .solid
            world.turn(MaterialBehavior.magicLiquid, .magicLiquid, direction: 1)
            XCTAssertEqual(world.cells[around[0]], .sand, "\(neighbor)")
            XCTAssertEqual(world.state.turnCount, 1, "\(neighbor)")
        }
    }

    /// Through the simulation: slime alone in the air falls one cell every third turn.
    func testFallingSlimeInTheSimulation() throws {
        var simulation = Simulation(seed: 4)
        let start = CellPosition(x: 5, y: 60)
        try simulation.enqueue(SimulationCommand(tick: 1, position: start, material: .slime))
        for tick in 1...90 {
            try simulation.advance()
            let expected = CellPosition(x: 5, y: start.y - tick / 3)
            XCTAssertEqual(try simulation.snapshot.material(at: expected), .slime, "tick \(tick)")
            XCTAssertEqual(Int(try simulation.thermalState(at: expected).turnCount), tick % 3, "tick \(tick)")
        }
    }

    func testOnlySlimeAndMagicLiquidCountTurns() {
        for material in Material.allCases {
            let limit = MaterialBehavior.forMaterial(material).turnCountLimit
            switch material {
            case .slime: XCTAssertEqual(limit, material.properties.viscosity)
            case .magicLiquid: XCTAssertEqual(limit, 8)
            default: XCTAssertEqual(limit, 1, "\(material)")
            }
            XCTAssertGreaterThanOrEqual(material.properties.viscosity, 1, "\(material)")
        }
    }

    /// No rule may leave a counter in a cell of another material: the save
    /// codecs refuse it.
    func testMixedWorldKeepsEveryTurnCountInRange() throws {
        for seed in 1...3 as ClosedRange<UInt64> {
            var random = SplitMix(state: seed)
            var simulation = Simulation(seed: seed)
            let materials = Material.allCases.filter { $0 != .empty }
                + [Material](repeating: .slime, count: 8) + [Material](repeating: .magicLiquid, count: 8)
            for x in -24...24 { for y in 0...40 where random.next() % 2 == 0 {
                try simulation.enqueue(SimulationCommand(
                    tick: 1, position: CellPosition(x: x, y: y),
                    material: materials[Int(random.next() % UInt64(materials.count))]))
            } }
            var counting = 0
            for tick in 1...60 {
                try simulation.advance()
                for chunk in simulation.snapshot.fullChunks {
                    for (index, material) in chunk.cells.enumerated() {
                        let state = chunk.thermalStates[index]
                        if state.turnCount > 0 { counting += 1 }
                        if !SaveCodec.isValidThermalState(state, of: material) {
                            XCTFail("seed \(seed) tick \(tick): \(material) holds \(state)")
                        }
                    }
                }
            }
            XCTAssertGreaterThan(counting, 1_000)
        }
    }
}

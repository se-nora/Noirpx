import XCTest
@testable import SimulationCore

final class MaterialMovementTests: XCTestCase {
    private func commands(_ entries: [(Material, Int, Int)]) -> [SimulationCommand] {
        entries.map { .init(tick: 1, position: .init(x: $0.1, y: $0.2), material: $0.0) }
    }

    func testDiagonalMovementCannotPassAnOccupiedSideForLiquids() throws {
        for material in [Material.water, .oil] {
            // Fire turns adjacent water/oil to steam, so exclude it from blockers
            for blocker in [Material.solid, .sand, .water] {
                var simulation = Simulation(seed: 0)
                let entries: [(Material, Int, Int)] = [
                    (material, 0, 0), (.solid, 0, -1), (.solid, -1, 0), (blocker, 1, 0),
                    (.solid, -2, -1), (.solid, -1, -1)
                ]
                for command in commands(entries) {
                    try simulation.enqueue(command)
                }
                try simulation.advance()
                XCTAssertEqual(try simulation.snapshot.material(at: .init(x: 0, y: 0)), material)
            }
        }
    }

    func testPowderDiagonalSlidesPastOccupiedSide() throws {
        for material in [Material.sand, .gunpowder, .gold] {
            var simulation = Simulation(seed: 0)
            // For gunpowder, also block the fast-fall (0,-2) to force diagonal slide
            var entries: [(Material, Int, Int)] = [
                (material, 0, 0), (.solid, 0, -1), (.solid, -1, 0), (.solid, 1, 0),
                (.empty, -1, -1), (.empty, 1, -1)
            ]
            if material == .gunpowder {
                entries.append((.solid, 0, -2))
            }
            for command in commands(entries) {
                try simulation.enqueue(command)
            }
            try simulation.advance()
            // Powder should slide diagonally (down-left or down-right) even though both side cells are occupied.
            let after = try simulation.snapshot.material(at: .init(x: 0, y: 0))
            XCTAssertEqual(after, .empty, "Powder \(material) should not stay at origin when diagonal slide is available")
            let atLeftDiag = try simulation.snapshot.material(at: .init(x: -1, y: -1))
            let atRightDiag = try simulation.snapshot.material(at: .init(x: 1, y: -1))
            XCTAssertTrue(atLeftDiag == material || atRightDiag == material,
                          "Powder \(material) should have slid to one of the diagonal targets")
        }
    }

    func testSandDisplacesWaterUpWithoutMovingItTwice() throws {
        var simulation = Simulation(seed: 0)
        let entries: [(Material, Int, Int)] = [
            (.sand, 0, 1), (.water, 0, 0),
            (.solid, -1, 0), (.solid, 1, 0),
            (.solid, -1, -1), (.solid, 0, -1), (.solid, 1, -1)
        ]
        for command in commands(entries) {
            try simulation.enqueue(command)
        }
        try simulation.advance()
        XCTAssertEqual(try simulation.snapshot.material(at: .init(x: 0, y: 0)), .sand)
        XCTAssertEqual(try simulation.snapshot.material(at: .init(x: 0, y: 1)), .water)
    }

    func testDisplacedWaterPrefersOpenSide() throws {
        var simulation = Simulation(seed: 0)
        let entries: [(Material, Int, Int)] = [
            (.sand, 0, 1), (.water, 0, 0), (.sand, 1, 0), (.solid, -1, 0),
            (.solid, -1, -1), (.solid, 0, -1), (.solid, 1, -1)
        ]
        for command in commands(entries) {
            try simulation.enqueue(command)
        }
        try simulation.advance()
        XCTAssertEqual(try simulation.snapshot.material(at: .init(x: 0, y: 0)), .sand)
        XCTAssertEqual(try simulation.snapshot.material(at: .init(x: 1, y: 0)), .water)
    }

    func testSandDisplacesWaterOnDiagonalWhenSideIsClear() throws {
        var simulation = Simulation(seed: 0)
        // Block down-left (-1,0) so sand must try down-right (1,0) regardless of random direction
        let entries: [(Material, Int, Int)] = [
            (.sand, 0, 1), (.water, 1, 0), (.solid, -1, 1), (.solid, 0, 0),
            (.solid, 2, 0), (.solid, 0, -1), (.solid, 1, -1), (.solid, 2, -1),
            (.solid, -1, 0)
        ]
        for command in commands(entries) {
            try simulation.enqueue(command)
        }
        try simulation.advance()
        XCTAssertEqual(try simulation.snapshot.material(at: .init(x: 1, y: 0)), .sand)
        XCTAssertEqual(try simulation.snapshot.material(at: .init(x: 1, y: 1)), .water)
    }

    func testUpwardSearchStopsAtFirstOccupiedCell() {
        let source = CellPosition(x: 1, y: 4)
        let destination = CellPosition(x: 0, y: 0)
        let occupied: Set<CellPosition> = [
            .init(x: -1, y: 0), .init(x: 1, y: 0),
            .init(x: 0, y: 1), .init(x: 0, y: 2)
        ]
        func material(_ position: CellPosition) -> Material {
            occupied.contains(position) ? .solid : .empty
        }
        // Upward search stops at first occupied cell (y=1), returns nil
        XCTAssertNil(MaterialMovement.displacedLiquidDestination(
            source: source, destination: destination, direction: 1, maximumY: 4,
            canVisit: { _ in true }, material: material, rng: { false }
        ))
        // Boundary at y=2 also returns nil
        XCTAssertNil(MaterialMovement.displacedLiquidDestination(
            source: source, destination: destination, direction: 1, maximumY: 2,
            canVisit: { _ in true }, material: material, rng: { false }
        ))
        // canVisit boundary at y=2 returns nil
        XCTAssertNil(MaterialMovement.displacedLiquidDestination(
            source: source, destination: destination, direction: 1, maximumY: 4,
            canVisit: { $0.y <= 2 }, material: material, rng: { false }
        ))
    }

    /// Displacement side order is keyed by tick, cell and draw index (independent of stream position).
    /// Verifies that adding acting cells elsewhere leaves every chunk outside the
    /// prefix chunks unchanged on every tick, while the cells cross chunk edges.
    func testDisplacementOrderIndependentOfStreamPosition() throws {
        let prefixChunks: Set<ChunkPosition> = [ChunkPosition(x: 1, y: 1), ChunkPosition(x: -2, y: -2)]
        func displacementChunks(_ simulation: Simulation) -> [ChunkSnapshot] {
            simulation.snapshot.fullChunks.filter { !prefixChunks.contains($0.position) }
        }
        func make(prefixCells: [(Int, Int)]) throws -> Simulation {
            var simulation = Simulation(seed: 999)
            for (px, py) in prefixCells {
                try simulation.enqueue(.init(tick: 1, position: CellPosition(x: px, y: py), material: .sand))
            }
            // Water at (0,0) gets displaced by sand from (0,1); side scan at destination (0,0)
            try simulation.enqueue(.init(tick: 1, position: CellPosition(x: 0, y: 0), material: .water))
            try simulation.enqueue(.init(tick: 1, position: CellPosition(x: 0, y: 1), material: .sand))
            try simulation.enqueue(.init(tick: 1, position: CellPosition(x: -1, y: 0), material: .solid))
            try simulation.enqueue(.init(tick: 1, position: CellPosition(x: 1, y: 0), material: .empty))
            try simulation.enqueue(.init(tick: 1, position: CellPosition(x: 0, y: -1), material: .solid))
            return simulation
        }
        var noPrefix = try make(prefixCells: [])
        var withPrefix = try make(prefixCells: [
            (100, 100), (101, 100), (-100, -100)
        ])
        for tick in 1...5 {
            try noPrefix.advance()
            try withPrefix.advance()
            XCTAssertTrue(displacementChunks(noPrefix).contains { $0.cells.contains(.water) }, "tick \(tick)")
            XCTAssertEqual(displacementChunks(noPrefix), displacementChunks(withPrefix),
                           "displacement side order depends on prefix cells / stream position at tick \(tick)")
        }
    }

    /// Direction parameter does NOT bias liquid diagonal/horizontal ordering.
    /// Fixed direction + mocked rng → same ordering regardless of direction sign.
    func testDirectionDoesNotBiasLiquidOrder() throws {
        var rngCalls = 0
        let source = CellPosition(x: 0, y: 0)
        let canVisit: (CellPosition) -> Bool = { _ in true }
        let material: (CellPosition) -> Material = { _ in .empty }
        let liquidBehavior = LiquidMovementBehavior()

        // Direction = +1
        rngCalls = 0
        let orderPlus = liquidBehavior.destinations(
            source: source, direction: 1, canVisit: canVisit, material: material,
            rng: { rngCalls &+= 1; return rngCalls & 1 == 0 }
        )

        // Direction = -1
        rngCalls = 0
        let orderMinus = liquidBehavior.destinations(
            source: source, direction: -1, canVisit: canVisit, material: material,
            rng: { rngCalls &+= 1; return rngCalls & 1 == 0 }
        )

        // Orders must be identical since mocked rng sequence is identical
        XCTAssertEqual(orderPlus, orderMinus, "Liquid diagonal/horizontal order depends on direction parameter")
    }

    /// Powder with empty cell below always falls straight down, never sideways/diagonally first.
    /// Verifies that pressure does not cause horizontal movement when down is available.
    func testPowderPrefersDown() throws {
        for material in [Material.sand, .gunpowder, .gold] {
            var simulation = Simulation(seed: 0)
            // Single powder cell at (0, 1) with empty below at (0, 0)
            // No pressure (no cells above), so it should fall straight down
            let entries: [(Material, Int, Int)] = [
                (material, 0, 1),
                (.empty, 0, 0),   // destination
                (.empty, -1, 0),  // left horizontal
                (.empty, 1, 0),   // right horizontal
                (.empty, -1, -1), // left diagonal
                (.empty, 1, -1),  // right diagonal
            ]
            for command in commands(entries) {
                try simulation.enqueue(command)
            }
            try simulation.advance()
            if material == .sand {
                try simulation.advance()
            }

            // Powder should have moved straight down to (0, 0)
            XCTAssertEqual(try simulation.snapshot.material(at: .init(x: 0, y: 0)), material,
                           "\(material) should fall straight down when below is empty")
            XCTAssertEqual(try simulation.snapshot.material(at: .init(x: 0, y: 1)), .empty,
                           "\(material) should vacate origin")

            // Verify it did NOT move sideways or diagonally
            XCTAssertEqual(try simulation.snapshot.material(at: .init(x: -1, y: 0)), .empty,
                           "\(material) should not move left when down is available")
            XCTAssertEqual(try simulation.snapshot.material(at: .init(x: 1, y: 0)), .empty,
                           "\(material) should not move right when down is available")
            XCTAssertEqual(try simulation.snapshot.material(at: .init(x: -1, y: -1)), .empty,
                           "\(material) should not move down-left when down is available")
            XCTAssertEqual(try simulation.snapshot.material(at: .init(x: 1, y: -1)), .empty,
                           "\(material) should not move down-right when down is available")
        }
    }

    /// Direction parameter does NOT bias displacement side scan.
    func testDirectionDoesNotBiasDisplacementSide() throws {
        let source = CellPosition(x: 0, y: 1)
        let destination = CellPosition(x: 0, y: 0)
        let canVisit: (CellPosition) -> Bool = { _ in true }
        let material: (CellPosition) -> Material = { pos in
            if pos == CellPosition(x: -1, y: 0) || pos == CellPosition(x: 1, y: 0) { return .empty }
            if pos == CellPosition(x: 0, y: -1) { return .solid }
            return .empty
        }

        var rngCalls = 0
        let plus = MaterialMovement.displacedLiquidDestination(
            source: source, destination: destination, direction: 1, maximumY: 4,
            canVisit: canVisit, material: material,
            rng: { rngCalls &+= 1; return rngCalls & 1 == 0 }
        )

        rngCalls = 0
        let minus = MaterialMovement.displacedLiquidDestination(
            source: source, destination: destination, direction: -1, maximumY: 4,
            canVisit: canVisit, material: material,
            rng: { rngCalls &+= 1; return rngCalls & 1 == 0 }
        )

        // Side scan order must be identical since mocked rng sequence is identical
        XCTAssertEqual(plus, minus, "Displacement side order depends on direction parameter")
    }
}

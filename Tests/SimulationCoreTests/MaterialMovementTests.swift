import XCTest
@testable import SimulationCore

final class MaterialMovementTests: XCTestCase {
    private let focus = CellPosition(x: 0, y: 0)

    private func commands(_ entries: [(Material, Int, Int)]) -> [SimulationCommand] {
        entries.map { .init(tick: 1, position: .init(x: $0.1, y: $0.2), material: $0.0) }
    }

    func testDiagonalMovementCannotPassAnOccupiedSideForLiquids() throws {
        for material in [Material.water, .oil] {
            // Fire turns adjacent water/oil to steam, so exclude it from blockers
            for blocker in [Material.solid, .sand, .water] {
                var simulation = Simulation(seed: 0)
                var resident = try ResidentSimulation(seed: 0, chunkWidth: 16)
                let entries: [(Material, Int, Int)] = [
                    (material, 0, 0), (.solid, 0, -1), (.solid, -1, 0), (blocker, 1, 0),
                    (.solid, -2, -1), (.solid, -1, -1)
                ]
                for command in commands(entries) {
                    try simulation.enqueue(command)
                    try resident.enqueue(command)
                }
                try simulation.advance()
                try resident.advance(focus: focus) { true }
                XCTAssertEqual(try simulation.snapshot.material(at: .init(x: 0, y: 0)), material)
                XCTAssertEqual(try resident.snapshot.material(at: .init(x: 0, y: 0)), material)
            }
        }
    }

    func testPowderDiagonalSlidesPastOccupiedSide() throws {
        for material in [Material.sand, .gunpowder, .gold] {
            var simulation = Simulation(seed: 0)
            var resident = try ResidentSimulation(seed: 0, chunkWidth: 16)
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
                try resident.enqueue(command)
            }
            try simulation.advance()
            try resident.advance(focus: focus) { true }
            // Powder should slide diagonally (down-left or down-right) even though both side cells are occupied.
            let after = try simulation.snapshot.material(at: .init(x: 0, y: 0))
            XCTAssertEqual(after, .empty, "Powder \(material) should not stay at origin when diagonal slide is available")
            let atLeftDiag = try simulation.snapshot.material(at: .init(x: -1, y: -1))
            let atRightDiag = try simulation.snapshot.material(at: .init(x: 1, y: -1))
            XCTAssertTrue(atLeftDiag == material || atRightDiag == material,
                          "Powder \(material) should have slid to one of the diagonal targets")
            let residentAfter = try resident.snapshot.material(at: .init(x: 0, y: 0))
            XCTAssertEqual(residentAfter, .empty, "Resident: Powder \(material) should not stay at origin")
        }
    }

    func testSandDisplacesWaterUpWithoutMovingItTwice() throws {
        var simulation = Simulation(seed: 0)
        var resident = try ResidentSimulation(seed: 0, chunkWidth: 16)
        let entries: [(Material, Int, Int)] = [
            (.sand, 0, 1), (.water, 0, 0),
            (.solid, -1, 0), (.solid, 1, 0),
            (.solid, -1, -1), (.solid, 0, -1), (.solid, 1, -1)
        ]
        for command in commands(entries) {
            try simulation.enqueue(command)
            try resident.enqueue(command)
        }
        try simulation.advance()
        try resident.advance(focus: focus, batchSize: 8) { true }
        for snapshot in [simulation.snapshot.material, resident.snapshot.material] {
            XCTAssertEqual(try snapshot(.init(x: 0, y: 0)), .sand)
            XCTAssertEqual(try snapshot(.init(x: 0, y: 1)), .water)
        }
    }

    func testDisplacedWaterPrefersOpenSide() throws {
        var simulation = Simulation(seed: 0)
        var resident = try ResidentSimulation(seed: 0, chunkWidth: 16)
        let entries: [(Material, Int, Int)] = [
            (.sand, 0, 1), (.water, 0, 0), (.sand, 1, 0), (.solid, -1, 0),
            (.solid, -1, -1), (.solid, 0, -1), (.solid, 1, -1)
        ]
        for command in commands(entries) {
            try simulation.enqueue(command)
            try resident.enqueue(command)
        }
        try simulation.advance()
        try resident.advance(focus: focus, batchSize: 8) { true }
        for snapshot in [simulation.snapshot.material, resident.snapshot.material] {
            XCTAssertEqual(try snapshot(.init(x: 0, y: 0)), .sand)
            XCTAssertEqual(try snapshot(.init(x: 1, y: 0)), .water)
        }
    }

    func testSandDisplacesWaterOnDiagonalWhenSideIsClear() throws {
        var simulation = Simulation(seed: 0)
        var resident = try ResidentSimulation(seed: 0, chunkWidth: 16)
        // Block down-left (-1,0) so sand must try down-right (1,0) regardless of random direction
        let entries: [(Material, Int, Int)] = [
            (.sand, 0, 1), (.water, 1, 0), (.solid, -1, 1), (.solid, 0, 0),
            (.solid, 2, 0), (.solid, 0, -1), (.solid, 1, -1), (.solid, 2, -1),
            (.solid, -1, 0)
        ]
        for command in commands(entries) {
            try simulation.enqueue(command)
            try resident.enqueue(command)
        }
        try simulation.advance()
        try resident.advance(focus: focus, batchSize: 8) { true }
        for snapshot in [simulation.snapshot.material, resident.snapshot.material] {
            XCTAssertEqual(try snapshot(.init(x: 1, y: 0)), .sand)
            XCTAssertEqual(try snapshot(.init(x: 1, y: 1)), .water)
        }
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
}

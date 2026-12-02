import XCTest
@testable import SimulationCore

final class CornerPileAvalancheTests: XCTestCase {
    private let focus = CellPosition(x: 0, y: 0)

    private func commands(_ entries: [(Material, Int, Int)]) -> [SimulationCommand] {
        entries.map { .init(tick: 1, position: .init(x: $0.1, y: $0.2), material: $0.0) }
    }

    private func runCornerPileTest(material: Material, tickCount: Int = 200) throws -> Int {
        var simulation = Simulation(seed: 0)
        var entries: [(Material, Int, Int)] = []

        // Build a 2x2 corner column at x=0,1 y=0..99 (100 cells high)
        for y in 0..<100 {
            for x in 0..<2 {
                entries.append((material, x, y))
            }
        }
        // Solid floor at y=-1 AND y=-2 for x in -2..3 to contain the pile
        // (gunpowder has fast-fall (0,-2) which would fall through y=-1)
        for x in -2...3 {
            entries.append((.solid, x, -1))
            entries.append((.solid, x, -2))
        }

        for command in commands(entries) {
            try simulation.enqueue(command)
        }

        for _ in 0..<tickCount {
            try simulation.advance()
        }

        // Measure width at floor level (y=0) and one above (y=1)
        let floorWidth = countOccupiedAtY(0, material: material, snapshot: simulation.snapshot)
        let aboveFloorWidth = countOccupiedAtY(1, material: material, snapshot: simulation.snapshot)
        return max(floorWidth, aboveFloorWidth)
    }

    private func countOccupiedAtY(_ y: Int, material: Material, snapshot: SimulationSnapshot) -> Int {
        var count = 0
        for x in -10...10 {
            if (try? snapshot.material(at: .init(x: x, y: y))) == material {
                count += 1
            }
        }
        return count
    }

    func testSandPileSpreads() throws {
        let width = try runCornerPileTest(material: .sand, tickCount: 200)
        // With angle of repose ~45°, 100 cells in 2x2 corner should spread to width >= 4 at base
        XCTAssertGreaterThanOrEqual(width, 4, "Sand pile should spread to width >= 4, got \(width)")
    }

    func testGunpowderPileSpreads() throws {
        let width = try runCornerPileTest(material: .gunpowder, tickCount: 200)
        XCTAssertGreaterThanOrEqual(width, 4, "Gunpowder pile should spread to width >= 4, got \(width)")
    }

    func testGoldPileSpreads() throws {
        let width = try runCornerPileTest(material: .gold, tickCount: 200)
        XCTAssertGreaterThanOrEqual(width, 4, "Gold pile should spread to width >= 4, got \(width)")
    }
}
import XCTest
@testable import SimulationCore

/// The defect that debris conservation fixes, seen only through what
/// `Simulation` publishes: matter thrown by a blast under water has no empty
/// cell beside it, and must still not vanish.
final class DebrisLossRegressionTests: XCTestCase {
    func testDebrisThrownUnderWaterIsNeverDestroyed() throws {
        for material in [Material.sand, .solid] {
            var sim = Simulation(seed: 1)
            // A walled pool 40 wide and 30 deep over a bed of the material.
            for y in -1...51 {
                for x in -1...40 {
                    let isWall = x < 0 || x > 39 || y < 0 || y > 50
                    if isWall || y < 38 {
                        let content: Material = y < 8 ? material : .water
                        sim.set(isWall ? .sanctuaryWall : content, at: CellPosition(x: x, y: y))
                    }
                }
            }
            func amount() -> Int {
                sim.snapshot.fullChunks.reduce(0) { sum, chunk in
                    sum + chunk.cells.count { $0 == material }
                } + sim.snapshot.debris.count { $0.material == material }
            }

            var exploded: Set<CellPosition> = []
            var blastCellCount = 0
            _ = sim.applyExplosion(input: ExplosionInput(center: CellPosition(x: 20, y: 7), radius: 6, power: 300),
                                   tick: 1, explodedCells: &exploded, blastCellCount: &blastCellCount)
            XCTAssertFalse(sim.snapshot.debris.isEmpty, "\(material)")
            let expected = amount()

            for tick in 1...200 where !sim.snapshot.debris.isEmpty {
                try sim.advance()
                XCTAssertEqual(amount(), expected, "\(material) destroyed, tick \(tick)")
            }
            XCTAssertTrue(sim.snapshot.debris.isEmpty, "\(material)")
        }
    }
}

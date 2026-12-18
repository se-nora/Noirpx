import XCTest
@testable import SimulationCore

/// Pins what an explosion leaves of a block of each material. The expected
/// counts guard the material catalog's hardness, indestructible tag and blast
/// fire and steam chances against any change in behaviour. Block sizes, seeds
/// and power are coverage choices.
final class MaterialBlastConversionTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }

    /// Helper: apply an explosion directly, as ExplosionPrimitiveTests does.
    private func apply(
        sim: inout Simulation,
        center: CellPosition,
        radius: Int,
        power: Int,
        tick: UInt64 = 1
    ) -> ExplosionResult {
        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        return sim.applyExplosion(
            input: ExplosionInput(center: center, radius: radius, power: power),
            tick: tick,
            explodedCells: &explodedCells,
            blastCellCount: &blastCellCount
        )
    }

    private func counts(
        around center: CellPosition = .init(x: 0, y: 0),
        halfSide: Int,
        _ material: (CellPosition) throws -> Material
    ) rethrows -> [Material: Int] {
        var result: [Material: Int] = [:]
        for y in -halfSide...halfSide {
            for x in -halfSide...halfSide {
                result[try material(p(center.x + x, center.y + y)), default: 0] += 1
            }
        }
        return result
    }

    /// A 9x9 block of the material, one tick to settle, then a radius-4,
    /// power-200 explosion at its centre.
    func testDeterministicBlastConversionPerMaterial() throws {
        var actual: [Material: [Material: Int]] = [:]
        for material in Material.allCases {
            var sim = Simulation(seed: 1)
            for y in -4...4 {
                for x in -4...4 {
                    try sim.enqueue(.init(tick: 1, position: p(x, y), material: material))
                }
            }
            try sim.advance()
            _ = apply(sim: &sim, center: p(0, 0), radius: 4, power: 200)
            let snapshot = sim.snapshot
            actual[material] = try counts(halfSide: 4) { try snapshot.material(at: $0) }
        }
        assertCounts(actual, equal: Self.deterministicExpected, scheduler: "deterministic")
    }

    private func assertCounts(
        _ actual: [Material: [Material: Int]],
        equal expected: [Material: [Material: Int]],
        scheduler: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        var mismatch = expected.count != Material.allCases.count
        for material in Material.allCases where actual[material] != expected[material] {
            mismatch = true
            XCTFail("\(scheduler) \(material): expected \(String(describing: expected[material])), "
                    + "got \(String(describing: actual[material]))", file: file, line: line)
        }
        if mismatch {
            XCTFail("\(scheduler) actual counts:\n\(Self.literal(actual))", file: file, line: line)
        }
    }

    private static func literal(_ table: [Material: [Material: Int]]) -> String {
        let rows = Material.allCases.map { material -> String in
            let cells = (table[material] ?? [:])
                .sorted { $0.key.rawValue < $1.key.rawValue }
                .map { ".\($0.key): \($0.value)" }
                .joined(separator: ", ")
            return "        .\(material): [\(cells)],"
        }
        return "[\n" + rows.joined(separator: "\n") + "\n    ]"
    }

    private static let deterministicExpected: [Material: [Material: Int]] = [
        .empty: [.empty: 81],
        .solid: [.empty: 30, .solid: 33, .sand: 14, .fire: 4],
        .sand: [.empty: 40, .sand: 28, .fire: 13],
        .water: [.empty: 34, .water: 28, .steam: 19],
        .fire: [.fire: 81],
        .pitch: [.empty: 34, .fire: 15, .pitch: 32],
        .oil: [.empty: 43, .fire: 13, .oil: 25],
        .steam: [.empty: 8, .steam: 73],
        .lava: [.empty: 26, .fire: 17, .steam: 13, .lava: 25],
        .acid: [.empty: 36, .steam: 20, .acid: 25],
        .blood: [.empty: 43, .fire: 13, .blood: 25],
        .slime: [.empty: 34, .fire: 15, .slime: 32],
        .ice: [.empty: 31, .steam: 18, .ice: 32],
        .gunpowder: [.empty: 45, .fire: 13, .gunpowder: 23],
        .gold: [.empty: 49, .fire: 4, .gold: 28],
        .magicLiquid: [.empty: 34, .fire: 15, .magicLiquid: 32],
        .sanctuaryWall: [.sanctuaryWall: 81],
        .crystal: [.crystal: 81],
        .corpse: [.empty: 45, .fire: 13, .corpse: 23],
        .bone: [.empty: 54, .bone: 27],
        .ash: [.empty: 58, .ash: 23],
        .topsoil: [.empty: 48, .fire: 9, .topsoil: 24],
        .sandstone: [.empty: 36, .fire: 4, .sandstone: 41],
        .denseRock: [.empty: 28, .fire: 1, .denseRock: 52],
        .volcanicRock: [.empty: 29, .fire: 4, .steam: 3, .volcanicRock: 45],
        .permafrost: [.empty: 33, .fire: 5, .steam: 17, .permafrost: 26],
        .coal: [.empty: 48, .fire: 9, .coal: 24],
        .wood: [.empty: 32, .fire: 13, .wood: 36],
        .metal: [.metal: 81],
        .glass: [.glass: 81],
    ]
}

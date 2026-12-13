import XCTest
@testable import SimulationCore

/// Pins what an explosion leaves of a block of each material, in both
/// schedulers. The expected counts were recorded from the sources before the
/// material catalog existed, so they guard the catalog's hardness,
/// indestructible tag and blast fire and steam chances against any change in
/// behaviour. Block sizes, seeds and power are coverage choices.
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

    /// A 7x7 block of the material with gunpowder at its centre and fire beside
    /// it; one resident tick ignites the gunpowder, whose radius-3 blast covers
    /// the block. Blast rolls depend only on position and tick; at this centre
    /// every material with a blast fire chance yields blast fire and water,
    /// ice, acid and lava yield steam.
    func testResidentBlastConversionPerMaterial() throws {
        var actual: [Material: [Material: Int]] = [:]
        for material in Material.allCases {
            let blockCounts = try residentBlast(of: material, center: p(-14, -1))
            if material != .gunpowder {
                XCTAssertNil(blockCounts[.gunpowder], "\(material): the gunpowder trigger did not go off")
            }
            actual[material] = blockCounts
        }
        assertCounts(actual, equal: Self.residentExpected, scheduler: "resident")
    }

    /// One resident tick of a 7x7 block of `material` around `center`, with
    /// gunpowder at the centre, fire to its left and the cells stepped before
    /// the gunpowder that touch it or the fire left empty, so no material
    /// (magic liquid) consumes the trigger first.
    private func residentBlast(of material: Material, center: CellPosition) throws -> [Material: Int] {
        let cleared: Set<CellPosition> = [
            p(center.x - 2, center.y - 1), p(center.x - 1, center.y - 1),
            p(center.x, center.y - 1), p(center.x + 1, center.y - 1),
            p(center.x - 2, center.y),
        ]
        var simulation = try ResidentSimulation(seed: 7, chunkWidth: 16)
        for y in -3...3 {
            for x in -3...3 {
                let position = p(center.x + x, center.y + y)
                let placed: Material
                if position == center {
                    placed = .gunpowder
                } else if position == p(center.x - 1, center.y) {
                    placed = .fire
                } else if cleared.contains(position) {
                    placed = .empty
                } else {
                    placed = material
                }
                try simulation.enqueue(SimulationCommand(
                    tick: 1, position: position, material: placed
                ))
            }
        }
        try simulation.advance(focus: center) { true }
        let snapshot = simulation.snapshot
        return try counts(around: center, halfSide: 3) { try snapshot.material(at: $0) }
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
        .sand: [.empty: 40, .sand: 27, .fire: 14],
        .water: [.empty: 35, .water: 25, .steam: 21],
        .fire: [.fire: 81],
        .pitch: [.empty: 34, .fire: 15, .pitch: 32],
        .oil: [.empty: 42, .fire: 15, .oil: 24],
        .steam: [.empty: 8, .steam: 73],
        .lava: [.empty: 26, .fire: 17, .steam: 14, .lava: 24],
        .acid: [.empty: 34, .steam: 23, .acid: 24],
        .blood: [.empty: 42, .fire: 15, .blood: 24],
        .slime: [.empty: 34, .fire: 15, .slime: 32],
        .ice: [.empty: 33, .steam: 21, .ice: 27],
        .gunpowder: [.empty: 42, .fire: 15, .gunpowder: 24],
        .gold: [.empty: 47, .fire: 4, .gold: 30],
        .magicLiquid: [.empty: 34, .fire: 15, .magicLiquid: 32],
        .sanctuaryWall: [.sanctuaryWall: 81],
        .crystal: [.crystal: 81],
        .corpse: [.empty: 42, .fire: 15, .corpse: 24],
        .bone: [.empty: 53, .bone: 28],
        .ash: [.empty: 57, .ash: 24],
    ]

    private static let residentExpected: [Material: [Material: Int]] = [
        .empty: [.empty: 48, .fire: 1],
        .solid: [.empty: 8, .solid: 38, .fire: 3],
        .sand: [.empty: 32, .sand: 8, .fire: 9],
        .water: [.empty: 35, .fire: 1, .steam: 13],
        .fire: [.empty: 6, .fire: 43],
        .pitch: [.empty: 28, .fire: 16, .pitch: 5],
        .oil: [.empty: 35, .fire: 14],
        .steam: [.empty: 6, .fire: 1, .steam: 42],
        .lava: [.empty: 15, .fire: 20, .steam: 3, .lava: 11],
        .acid: [.empty: 35, .fire: 1, .steam: 10, .acid: 3],
        .blood: [.empty: 35, .fire: 14],
        .slime: [.empty: 25, .fire: 15, .slime: 9],
        .ice: [.empty: 31, .fire: 1, .steam: 7, .ice: 10],
        .gunpowder: [.empty: 37, .fire: 12],
        .gold: [.empty: 29, .fire: 3, .gold: 17],
        .magicLiquid: [.empty: 29, .fire: 15, .magicLiquid: 5],
        .sanctuaryWall: [.empty: 6, .fire: 1, .sanctuaryWall: 42],
        .crystal: [.empty: 6, .fire: 1, .crystal: 42],
        .corpse: [.empty: 35, .fire: 9, .corpse: 5],
        .bone: [.empty: 34, .fire: 1, .bone: 14],
        .ash: [.empty: 48, .fire: 1],
    ]
}

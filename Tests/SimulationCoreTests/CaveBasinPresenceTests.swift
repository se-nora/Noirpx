/// The daily worlds hold open pools a player can walk up to.
import SimulationCore
import WorldTestSupport
import XCTest

final class CaveBasinPresenceTests: XCTestCase {
    /// World `i` is the `i`-th daily seed at level `i + 1`, as a run builds it.
    nonisolated(unsafe) static let runs = Result {
        try DailyWorld.seeds.enumerated().map { index, seed in
            try CaveRun(seed: seed, width: 1024, height: 512, level: index + 1)
        }
    }

    private static let liquids: Set<Material> = [.water, .oil, .blood, .slime, .acid, .lava]
    /// The narrowest surface that counts as a pool, and the open rows above it.
    private static let width = 5
    private static let headroom = 16

    /// Each basin draws its liquid, so no one liquid is certain to be among five
    /// worlds. Two different ones are missing only if every open pool of all five
    /// holds the same liquid or none holds any.
    func testDailyRunsHoldOpenPoolsOfTwoLiquids() throws {
        var found: Set<Material> = []
        for run in try Self.runs.get() {
            let cells = run.world.cells
            for (position, material) in cells where Self.liquids.contains(material) && !found.contains(material) {
                if isOpenPool(of: material, from: position, in: cells) { found.insert(material) }
            }
        }
        XCTAssertGreaterThanOrEqual(found.count, 2, "open pools of fewer than two liquids: \(found)")
    }

    /// Whether a surface of the liquid starts at `left`: a level row of it between
    /// rock or glass, with nothing above.
    private func isOpenPool(of liquid: Material, from left: CellPosition, in cells: [CellPosition: Material]) -> Bool {
        func material(_ x: Int, _ y: Int) -> Material { cells[CellPosition(x: x, y: y)] ?? .empty }
        let walls: Set<Material> = [.solid, .glass]
        guard walls.contains(material(left.x - 1, left.y)) else { return false }
        var right = left.x
        while material(right + 1, left.y) == liquid { right += 1 }
        guard right - left.x + 1 >= Self.width, walls.contains(material(right + 1, left.y)) else { return false }
        return (left.x...right).allSatisfy { x in
            (1...Self.headroom).allSatisfy { material(x, left.y + $0) == .empty }
        }
    }
}

/// Tests for `CreatureRemains.layout` and the remains a creature leaves in a
/// Cave Run when it dies.
@testable import SimulationCore
import XCTest

final class CreatureRemainsTests: XCTestCase {

    func testFootprintPerSpecies() {
        for entry in speciesCatalog {
            let origin = CellPosition(x: 10, y: 20)
            let cells = CreatureRemains.layout(species: entry, origin: origin) { _ in true }
            let fluid = max(0, entry.bloodCellCount)
            let corpse = max(0, entry.corpseCellCount)
            let bone = max(0, entry.boneGibCount)
            XCTAssertEqual(cells.count, min(fluid + corpse + bone, CreatureRemains.maxCellsPerDeath), entry.id)

            let expected = Array(repeating: entry.deathFluid, count: fluid)
                + Array(repeating: Material.corpse, count: corpse)
                + Array(repeating: Material.bone, count: bone)
            XCTAssertEqual(cells.map(\.material), Array(expected.prefix(cells.count)), "\(entry.id) material order")

            let width = max(1, entry.width)
            var seen: Set<CellPosition> = []
            for (index, cell) in cells.enumerated() {
                XCTAssertTrue(seen.insert(cell.position).inserted, "\(entry.id) duplicate cell \(cell.position)")
                XCTAssertEqual(cell.position.x, origin.x + index % width, "\(entry.id) scan x at \(index)")
                XCTAssertEqual(cell.position.y, origin.y + index / width, "\(entry.id) scan y at \(index)")
            }
        }

        let crawler = CreatureRemains.layout(species: species(for: .crawler), origin: CellPosition(x: 0, y: 0)) { _ in true }
        XCTAssertEqual(crawler.map(\.material), [.blood, .blood, .blood, .corpse,
                                                 .corpse, .corpse, .corpse, .corpse,
                                                 .corpse, .bone, .bone])
        XCTAssertEqual(crawler.last?.position, CellPosition(x: 2, y: 2))
    }

    func testUnplaceableCellsReduceRemains() {
        let crawler = species(for: .crawler)
        let origin = CellPosition(x: 0, y: 0)

        let none = CreatureRemains.layout(species: crawler, origin: origin) { _ in false }
        XCTAssertTrue(none.isEmpty, "no placeable cell leaves no remains")

        let bottomRowOnly = CreatureRemains.layout(species: crawler, origin: origin) { $0.y == origin.y }
        XCTAssertEqual(bottomRowOnly.map(\.material), [.blood, .blood, .blood, .corpse],
                       "fewer placeable cells give fewer remains, in material order")

        let skipColumn = CreatureRemains.layout(species: crawler, origin: origin) { $0.x != origin.x + 1 }
        XCTAssertEqual(skipColumn.count, 11, "enough rows remain for every cell")
        XCTAssertFalse(skipColumn.contains { $0.position.x == origin.x + 1 })

        let wormRemains = CreatureRemains.layout(species: species(for: .smallWorm), origin: origin) { _ in true }
        XCTAssertEqual(wormRemains.count, species(for: .smallWorm).bloodCellCount, "worms leave only fluid")
    }

    func testMidAirKillLeavesCorpseRestingBelow() throws {
        let width = 64
        let height = 48
        var cells: [CellPosition: Material] = [:]
        for x in 0..<width {
            cells[CellPosition(x: x, y: 0)] = .solid
        }
        // The player stands on a ledge above the exit band (y <= height / 16),
        // so the level does not latch complete and freeze the world.
        for x in 50..<width {
            cells[CellPosition(x: x, y: 9)] = .solid
        }
        var run = try CaveRun.authored(seed: 11, width: width, height: height, cells: cells,
                                       playerPosition: CellPosition(x: 55, y: 10))
        let spawned = run.requestCreatureSpawn(kind: .crawler, at: CellPosition(x: 20, y: 30))
        XCTAssertNotNil(spawned)
        let index = run.creatures.count - 1

        for _ in 0..<10 where run.creatures[index].alive {
            let position = run.creatures[index].position
            run.testInjectDamage(projectilePaths: [(projectileId: 1,
                                                    cells: [position, CellPosition(x: position.x + 1, y: position.y)],
                                                    damageType: .physical, damageBonus: 0, owner: .player)],
                                 explosion: nil)
            run.advanceCreatures()
        }
        XCTAssertFalse(run.creatures[index].alive)
        XCTAssertGreaterThan(run.creatures[index].position.y, 10, "the kill happens in mid-air")

        for _ in 0..<150 {
            try run.advance(horizontal: 0, jump: false)
        }
        XCTAssertFalse(run.levelComplete, "the world kept advancing")

        var corpseCells: [CellPosition] = []
        var boneCells: [CellPosition] = []
        for y in 0..<height {
            for x in 0..<width {
                let position = CellPosition(x: x, y: y)
                switch run.simulation.materialForGameplay(at: position) {
                case .corpse: corpseCells.append(position)
                case .bone: boneCells.append(position)
                default: break
                }
            }
        }
        XCTAssertFalse(corpseCells.isEmpty, "the corpse is painted")
        XCTAssertLessThanOrEqual(corpseCells.count, species(for: .crawler).corpseCellCount)
        for position in corpseCells + boneCells {
            XCTAssertLessThanOrEqual(position.y, 8, "remains fell to the floor: \(position)")
            let below = run.simulation.materialForGameplay(at: CellPosition(x: position.x, y: position.y - 1))
            XCTAssertNotEqual(below, .empty, "remains rest on something: \(position)")
        }
    }
}

/// Tests for loot pickups in a Cave Run: spawning on death, collection by the
/// character, the live cap, expiry, falling, and the sanctuary clear.
@testable import SimulationCore
import XCTest

final class PickupCollectionTests: XCTestCase {

    // MARK: - Helpers

    /// Player body spans x 50...54, y 1...9 on a solid floor at y = 0.
    private let playerPosition = CellPosition(x: 50, y: 1)

    private func makeFloorRun(seed: UInt64 = 7) throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for x in 0..<64 {
            cells[CellPosition(x: x, y: 0)] = .solid
        }
        return try CaveRun.authored(seed: seed, width: 64, height: 32, cells: cells,
                                    playerPosition: playerPosition)
    }

    /// Spawns `kind` at `position` and damages it until it dies.
    private func spawnAndKill(_ kind: Creature.Kind, at position: CellPosition,
                              in run: inout CaveRun) throws -> Int {
        let id = try XCTUnwrap(run.requestCreatureSpawn(kind: kind, at: position))
        let index = try XCTUnwrap(run.creatures.firstIndex { $0.id == id })
        for _ in 0..<20 where run.creatures[index].alive {
            let cell = run.creatures[index].position
            run.testInjectDamage(projectilePaths: [(projectileId: 1,
                                                    cells: [cell, CellPosition(x: cell.x + 1, y: cell.y)],
                                                    damageType: .physical, damageBonus: 5, owner: .player)],
                                 explosion: nil)
            run.advanceCreatures()
        }
        XCTAssertFalse(run.creatures[index].alive, "\(kind) dies")
        return index
    }

    private func flaskDrops(_ run: CaveRun) -> [FlaskFill] {
        run.pickups.compactMap { pickup in
            if case .flask(let fill) = pickup.drop { return fill }
            return nil
        }
    }

    // MARK: - Collection

    func testGoldPickupCreditsRunGoldOnceAndDisappears() throws {
        var run = try makeFloorRun()
        run.testAppendPickup(.gold(amount: 7), at: CellPosition(x: 55, y: 1))
        run.testAppendPickup(.gold(amount: 3), at: CellPosition(x: 10, y: 1))
        XCTAssertEqual(run.runGold, 0)

        run.advancePickups()
        XCTAssertEqual(run.runGold, 7, "the adjacent pickup credits its amount")
        XCTAssertEqual(run.pickups.map(\.id), [2], "the collected pickup is gone; the far one stays")

        run.advancePickups()
        XCTAssertEqual(run.runGold, 7, "a pickup credits only once")
    }

    func testFlaskPickupFillsToCapacityOverflowLost() throws {
        var run = try makeFloorRun()
        XCTAssertEqual(run.flask.collect(material: .water, cells: 12), 12)
        run.testAppendPickup(.flask(FlaskFill(material: .oil, cells: 6)), at: CellPosition(x: 49, y: 1))

        run.advancePickups()
        XCTAssertTrue(run.pickups.isEmpty, "the flask pickup is consumed")
        XCTAssertEqual(run.flask.contents, [.water: 12, .oil: 4], "fills to capacity; overflow is lost")
        XCTAssertTrue(run.flask.isFull)

        run.testAppendPickup(.flask(FlaskFill(material: .acid, cells: 2)), at: CellPosition(x: 49, y: 1))
        run.advancePickups()
        XCTAssertTrue(run.pickups.isEmpty, "a full flask still consumes the pickup")
        XCTAssertEqual(run.flask.contents, [.water: 12, .oil: 4], "a full flask takes nothing")
    }

    // MARK: - Death drops

    func testCarryingCreatureDropsExactlyOneFlask() throws {
        let carried = try XCTUnwrap(species(for: .healmender).carriedFlask)
        for seed in UInt64(1)...6 {
            var run = try makeFloorRun(seed: seed)
            let index = try spawnAndKill(.healmender, at: CellPosition(x: 20, y: 1), in: &run)
            XCTAssertEqual(flaskDrops(run), [carried], "seed \(seed): the carried flask and no other")
            XCTAssertNil(run.creatures[index].carriedFlask, "the carried flask leaves the creature")
        }
    }

    func testNonCarryingCreatureDropsAtMostOneFlask() throws {
        for entry in speciesCatalog where entry.carriedFlask == nil {
            for seed in UInt64(0)..<256 {
                let drops = LootTable.drops(for: entry, carriedFlask: nil, seed: seed)
                let flasks = drops.filter { if case .flask = $0 { return true } else { return false } }
                XCTAssertLessThanOrEqual(flasks.count, 1, "\(entry.id) seed \(seed)")
            }
        }
        for seed in UInt64(1)...6 {
            var run = try makeFloorRun(seed: seed)
            _ = try spawnAndKill(.crawler, at: CellPosition(x: 20, y: 1), in: &run)
            XCTAssertLessThanOrEqual(flaskDrops(run).count, 1, "seed \(seed)")
            XCTAssertTrue(run.pickups.contains { $0.drop == .gold(amount: 5) }, "seed \(seed): guaranteed gold")
        }
    }

    func testDeathProcessedOnceNoDuplicateDrops() throws {
        var run = try makeFloorRun()
        let index = try spawnAndKill(.crawler, at: CellPosition(x: 20, y: 1), in: &run)
        let pickupsAfterDeath = run.pickups
        XCTAssertFalse(pickupsAfterDeath.isEmpty)
        XCTAssertEqual(run.runKills, 1)

        let position = run.creatures[index].position
        for _ in 0..<5 {
            run.testInjectDamage(projectilePaths: [(projectileId: 1,
                                                    cells: [position, CellPosition(x: position.x + 1, y: position.y)],
                                                    damageType: .physical, damageBonus: 5, owner: .player)],
                                 explosion: nil)
            run.advanceCreatures()
        }
        XCTAssertEqual(run.pickups, pickupsAfterDeath, "a dead creature drops nothing more")
        XCTAssertEqual(run.runKills, 1, "the death counts once")

        try run.testAdvanceSimulation()
        var corpseCells = 0
        for y in 0..<32 {
            for x in 0..<64 where run.simulation.materialForGameplay(at: CellPosition(x: x, y: y)) == .corpse {
                corpseCells += 1
            }
        }
        XCTAssertEqual(corpseCells, species(for: .crawler).corpseCellCount, "remains are painted once")
    }

    // MARK: - Lifecycle

    func testLiveCapEvictsOldestFirst() throws {
        var run = try makeFloorRun()
        for index in 0..<(CaveRun.maxLivePickups + 1) {
            run.testAppendPickup(.gold(amount: 1), at: CellPosition(x: 2 + index, y: 1))
        }
        XCTAssertEqual(run.pickups.count, CaveRun.maxLivePickups)
        XCTAssertEqual(run.pickups.map(\.id), Array(UInt64(2)...UInt64(CaveRun.maxLivePickups + 1)),
                       "the oldest pickup is evicted first")
    }

    func testPickupExpiresAfterLifetime() throws {
        var run = try makeFloorRun()
        run.testAppendPickup(.gold(amount: 1), at: CellPosition(x: 10, y: 1))
        for _ in 0..<(PickupEntity.lifetimeTicks - 1) {
            run.advancePickups()
        }
        XCTAssertEqual(run.pickups.map(\.remainingTicks), [1], "alive until its last tick")
        run.advancePickups()
        XCTAssertTrue(run.pickups.isEmpty, "expired after lifetimeTicks")
        XCTAssertEqual(run.runGold, 0, "expiry credits nothing")
    }

    func testPickupFallsToTerrain() throws {
        var run = try makeFloorRun()
        run.testAppendPickup(.gold(amount: 1), at: CellPosition(x: 10, y: 20))
        for _ in 0..<5 {
            run.advancePickups()
        }
        XCTAssertEqual(run.pickups.first?.position, CellPosition(x: 10, y: 15), "one cell per tick")
        for _ in 0..<30 {
            run.advancePickups()
        }
        XCTAssertEqual(run.pickups.first?.position, CellPosition(x: 10, y: 1), "rests on the floor")
    }

    func testSanctuaryClearsPickups() throws {
        var run = try CaveRun(seed: 42, width: 256, height: 128)
        run.testAppendPickup(.gold(amount: 2), at: run.world.spawn)
        XCTAssertEqual(run.pickups.count, 1)
        run.enterSanctuary(unlockedSpellIds: [])
        XCTAssertTrue(run.pickups.isEmpty, "loot does not follow the player into the sanctuary")
    }
}

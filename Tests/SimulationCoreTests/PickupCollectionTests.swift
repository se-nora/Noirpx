/// Tests for loot pickups in a Cave Run: spawning on death, collection by the
/// character, the live cap, expiry, falling, and the sanctuary clear.
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class PickupCollectionTests: XCTestCase {

    // MARK: - Helpers

    /// Player body spans x 50...56, y 1...16 on a solid floor at y = 0.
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
                                 explosions: [])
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
        run.testAppendPickup(.gold(amount: 7), at: CellPosition(x: playerPosition.x + FixtureCharacter.width, y: 1))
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
                                 explosions: [])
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
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        run.testAppendPickup(.gold(amount: 2), at: run.world.spawn)
        XCTAssertEqual(run.pickups.count, 1)
        run.enterSanctuary(unlockedSpellIds: [])
        XCTAssertTrue(run.pickups.isEmpty, "loot does not follow the player into the sanctuary")
    }

    // MARK: - Wand parts

    private let loadoutKinds: [Creature.Kind] = [.spitling, .burstback, .turretmoth]

    private func isPart(_ drop: LootDrop) -> Bool {
        if case .wandPart = drop { return true }
        return false
    }

    private func droppedParts(_ run: CaveRun) -> [WandPart] {
        run.pickups.compactMap { pickup in
            if case .wandPart(let part) = pickup.drop { return part }
            return nil
        }
    }

    private func part(_ partId: String) -> WandPart {
        WandPart(partType: .grip, tier: 1, partId: partId)
    }

    /// Adds `kind` at `position`, kills it, and advances one tick so the death is processed.
    @discardableResult
    private func addAndKill(_ kind: Creature.Kind, at position: CellPosition,
                            in run: inout CaveRun) throws -> UInt64 {
        let id = try XCTUnwrap(run.addCreature(kind: kind, at: position), "\(kind) is placed")
        run.killCreature(id: id)
        try run.advance(horizontal: 0, jump: false)
        return id
    }

    func testDeathDropsKeepGoldAndFlaskIdenticalToLootTableDrops() {
        let forced = FlaskFill(material: .water, cells: 3)
        for kind in Creature.Kind.allCases {
            let entry = species(for: kind)
            for carried in [entry.carriedFlask, forced] {
                for seed in UInt64(0)..<256 {
                    let base = LootTable.drops(for: entry, carriedFlask: carried, seed: seed)
                    let drops = LootTable.deathDrops(for: entry, partLoot: WandPartDropTable.loot(for: kind),
                                                     carriedFlask: carried, seed: seed, level: 1, creatureId: 9)
                    XCTAssertEqual(Array(drops.prefix(base.count)), base, "\(kind) seed \(seed)")
                    XCTAssertTrue(drops.dropFirst(base.count).allSatisfy(isPart), "\(kind) seed \(seed)")
                    XCTAssertLessThanOrEqual(drops.count, 4, "\(kind) seed \(seed)")
                    XCTAssertLessThanOrEqual(drops.count - base.count, 3, "\(kind) seed \(seed)")
                }
            }
        }
    }

    func testCrawlerKillKeepsGoldAndFlaskPickupPositions() throws {
        let offsets = [0, 1, -1, 2]
        var killsWithPart = 0
        for seed in UInt64(1)...64 {
            var run = try makeFloorRun(seed: seed)
            let index = try spawnAndKill(.crawler, at: CellPosition(x: 20, y: 1), in: &run)
            let dead = run.creatures[index]
            let lootSeed = LootTable.seed(runSeed: run.seed, creatureId: dead.id,
                                          deathTick: run.simulation.snapshot.tick)
            let base = LootTable.drops(for: species(for: .crawler), carriedFlask: nil, seed: lootSeed)
            XCTAssertEqual(Array(run.pickups.prefix(base.count).map(\.drop)), base, "seed \(seed)")
            let expected = (0..<base.count).map {
                CellPosition(x: dead.center.x + offsets[$0], y: dead.position.y + dead.height)
            }
            XCTAssertEqual(Array(run.pickups.prefix(base.count).map(\.position)), expected, "seed \(seed)")
            if !droppedParts(run).isEmpty { killsWithPart += 1 }
        }
        XCTAssertGreaterThan(killsWithPart, 0, "the comparison covers deaths that also drop a part")
    }

    func testSpeciesWithoutPartLootNeverDropParts() throws {
        let withPartLoot: Set<Creature.Kind> = [.crawler, .basher, .spitling, .burstback, .turretmoth]
        var goldPickups = 0
        for kind in Creature.Kind.allCases where !withPartLoot.contains(kind) {
            for seed in UInt64(1)...8 {
                var run = try makeFloorRun(seed: seed)
                try addAndKill(kind, at: CellPosition(x: 20, y: 1), in: &run)
                XCTAssertEqual(droppedParts(run), [], "\(kind) seed \(seed)")
                goldPickups += run.pickups.filter { if case .gold = $0.drop { return true } else { return false } }.count
            }
        }
        XCTAssertGreaterThan(goldPickups, 0, "the kills really drop loot")
    }

    func testLoadoutSpeciesDeathDropsCarryOneToThreeParts() {
        for kind in loadoutKinds {
            var counts: Set<Int> = []
            for seed in UInt64(0)..<256 {
                let drops = LootTable.deathDrops(for: species(for: kind), partLoot: WandPartDropTable.loot(for: kind),
                                                 carriedFlask: nil, seed: seed, level: 1, creatureId: 1)
                let parts = drops.filter(isPart).count
                XCTAssertTrue((1...3).contains(parts), "\(kind) seed \(seed): \(parts) parts")
                XCTAssertLessThanOrEqual(parts, 4 - (drops.count - parts), "\(kind) seed \(seed)")
                counts.insert(parts)
            }
            XCTAssertEqual(counts, [1, 2, 3], "\(kind)")
        }
    }

    func testLoadoutSpeciesKillsSpawnPartPickupsWithLevelAndCreatureIds() throws {
        for kind in loadoutKinds {
            var run = try makeFloorRun()
            let id = try addAndKill(kind, at: CellPosition(x: 20, y: 1), in: &run)
            let partIds = droppedParts(run).map(\.partId)
            XCTAssertFalse(partIds.isEmpty, "\(kind)")
            XCTAssertEqual(partIds, partIds.indices.map { "part-L\(run.level)-C\(id)-\($0)" }, "\(kind)")
        }
    }

    func testWalkingOntoPartAppendsExactPart() throws {
        var run = try makeFloorRun()
        let dropped = WandPart(partType: .emitter, tier: 2,
                               statDeltas: WandStatDeltas(capacityDelta: -1, rechargeDelta: 40),
                               flags: [.chainCast], partId: "walk")
        run.testAppendPickup(.wandPart(dropped), at: CellPosition(x: playerPosition.x + FixtureCharacter.width, y: 1))
        XCTAssertEqual(run.carriedParts, [])

        run.advancePickups()
        XCTAssertEqual(run.carriedParts, [dropped])
        XCTAssertTrue(run.pickups.isEmpty, "the part pickup is consumed")
    }

    func testPartPickupStaysWhenCarriedPartsFull() throws {
        var run = try makeFloorRun()
        let carried = (0..<24).map { part("held-\($0)") }
        run.testSetCarriedParts(carried)
        run.testAppendPickup(.wandPart(part("extra")), at: CellPosition(x: playerPosition.x + FixtureCharacter.width, y: 1))
        let remaining = try XCTUnwrap(run.pickups.first).remainingTicks

        run.advancePickups()
        XCTAssertEqual(run.carriedParts, carried)
        XCTAssertEqual(run.pickups.map(\.drop), [.wandPart(part("extra"))], "the part waits on the ground")
        XCTAssertEqual(run.pickups.first?.remainingTicks, remaining - 1, "it still ages")
    }

    func testPartsAreCarriedInCollectionOrderAndTheLowerIdTakesTheLastSlot() throws {
        var run = try makeFloorRun()
        let carried = (0..<23).map { part("held-\($0)") }
        run.testSetCarriedParts(carried)
        run.testAppendPickup(.wandPart(part("lower-id")), at: CellPosition(x: playerPosition.x + FixtureCharacter.width, y: 1))
        run.testAppendPickup(.wandPart(part("higher-id")), at: CellPosition(x: 49, y: 1))

        run.advancePickups()
        XCTAssertEqual(run.carriedParts, carried + [part("lower-id")], "the 24th slot fills, at the end")
        XCTAssertEqual(run.pickups.map(\.drop), [.wandPart(part("higher-id"))])
    }

    func testTwoDeathsInOneTickHaveUniquePartIds() throws {
        var run = try makeFloorRun()
        let first = try XCTUnwrap(run.addCreature(kind: .spitling, at: CellPosition(x: 10, y: 1)))
        let second = try XCTUnwrap(run.addCreature(kind: .spitling, at: CellPosition(x: 30, y: 1)))
        run.killCreature(id: first)
        run.killCreature(id: second)
        try run.advance(horizontal: 0, jump: false)

        let partIds = droppedParts(run).map(\.partId)
        XCTAssertTrue(partIds.contains { $0.hasPrefix("part-L1-C\(first)-") })
        XCTAssertTrue(partIds.contains { $0.hasPrefix("part-L1-C\(second)-") })
        XCTAssertEqual(Set(partIds).count, partIds.count)
    }

    func testSameSeedSameInputsSamePartPickupsAndCarriedParts() throws {
        func play() throws -> (dropped: [WandPart], pickups: [PickupEntity], carried: [WandPart]) {
            // A raised floor: on the bottom floor the player stands in the exit band,
            // and the completed level would ignore every later tick.
            var cells: [CellPosition: Material] = [:]
            for x in 0..<64 {
                cells[CellPosition(x: x, y: 15)] = .solid
            }
            var run = try CaveRun.authored(seed: 7, width: 64, height: 32, cells: cells,
                                           playerPosition: CellPosition(x: 50, y: 16))
            try addAndKill(.spitling, at: CellPosition(x: 40, y: 16), in: &run)
            let dropped = droppedParts(run)
            for _ in 0..<30 {
                try run.advance(horizontal: -1, jump: false)
            }
            XCTAssertFalse(run.levelComplete, "the world kept advancing")
            return (dropped, run.pickups, run.carriedParts)
        }
        let first = try play()
        let second = try play()
        XCTAssertFalse(first.carried.isEmpty, "the walk collects a part")
        XCTAssertEqual(first.dropped, second.dropped)
        XCTAssertEqual(first.pickups, second.pickups)
        XCTAssertEqual(first.carried, second.carried)
    }

    func testSanctuaryClearsPartPickups() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        run.testAppendPickup(.wandPart(part("left-behind")), at: run.world.spawn)
        run.enterSanctuary(unlockedSpellIds: [])
        XCTAssertTrue(run.pickups.isEmpty)
        XCTAssertEqual(run.carriedParts, [], "an uncollected part is not carried")
    }
}

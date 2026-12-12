/// Tests for `LootTable`: the per-death seed, drop ordering and caps, and the
/// catalog's remains and loot tuning.
@testable import SimulationCore
import XCTest

final class LootTableTests: XCTestCase {

    func testSeedIsDeterministic() {
        let first = LootTable.seed(runSeed: 42, creatureId: 7, deathTick: 300)
        XCTAssertEqual(first, LootTable.seed(runSeed: 42, creatureId: 7, deathTick: 300))
        XCTAssertNotEqual(first, LootTable.seed(runSeed: 43, creatureId: 7, deathTick: 300))
        XCTAssertNotEqual(first, LootTable.seed(runSeed: 42, creatureId: 7, deathTick: 301))

        let crawler = species(for: .crawler)
        XCTAssertEqual(LootTable.drops(for: crawler, carriedFlask: nil, seed: first),
                       LootTable.drops(for: crawler, carriedFlask: nil, seed: first))
    }

    func testDifferentCreatureIdsDiffer() {
        let seeds = (UInt64(1)...64).map { LootTable.seed(runSeed: 42, creatureId: $0, deathTick: 100) }
        XCTAssertEqual(Set(seeds).count, 64, "every creature id gets its own loot seed")

        let table = species(for: .crawler).lootTable
        XCTAssertEqual(table, .standard)
        let crawler = species(for: .crawler)
        var dropLists: [[LootDrop]] = []
        for seed in seeds {
            let drops = LootTable.drops(for: crawler, carriedFlask: nil, seed: seed)
            if !dropLists.contains(drops) {
                dropLists.append(drops)
            }
        }
        XCTAssertGreaterThanOrEqual(dropLists.count, 2, "the standard table must vary across creature ids")
    }

    func testCarriedFlaskSkipsFlaskRolls() {
        let flaskOnly = makeSpecies(goldDropCount: 0, lootTable: LootTable(rolls: 3, entries: [
            LootEntry(drop: .flask(FlaskFill(material: .water, cells: 6)), weight: 1),
        ]))
        let carried = FlaskFill(material: .acid, cells: 4)
        for seed in UInt64(0)..<32 {
            let drops = LootTable.drops(for: flaskOnly, carriedFlask: carried, seed: seed)
            XCTAssertEqual(drops, [.flask(carried)], "a carried flask leaves no flask candidates (seed \(seed))")

            let rolled = LootTable.drops(for: flaskOnly, carriedFlask: nil, seed: seed)
            XCTAssertEqual(rolled, [.flask(FlaskFill(material: .water, cells: 6))],
                           "at most one rolled flask per death (seed \(seed))")
        }
    }

    func testDropsCappedPerDeath() {
        let goldOnly = makeSpecies(goldDropCount: 5, lootTable: LootTable(rolls: 10, entries: [
            LootEntry(drop: .gold(amount: 1), weight: 1),
        ]))
        let carried = FlaskFill(material: .water, cells: 8)
        let drops = LootTable.drops(for: goldOnly, carriedFlask: carried, seed: 99)
        XCTAssertEqual(drops.count, LootTable.maxDropsPerDeath)
        XCTAssertEqual(drops, [.flask(carried), .gold(amount: 5), .gold(amount: 1), .gold(amount: 1)],
                       "carried flask, then guaranteed gold, then rolls until the cap")
    }

    /// Gold and flask drops must not move when other death loot is added. The
    /// expected lists come from splitmix64 over the standard weights, not from
    /// the function under test.
    func testStandardTableAndCrawlerDropsArePinned() {
        XCTAssertEqual(LootTable.standard, LootTable(rolls: 1, entries: [
            LootEntry(drop: nil, weight: 6),
            LootEntry(drop: .gold(amount: 3), weight: 3),
            LootEntry(drop: .flask(FlaskFill(material: .water, cells: 6)), weight: 1),
        ]))

        let guaranteed = LootDrop.gold(amount: 5)
        let flask = LootDrop.flask(FlaskFill(material: .water, cells: 6))
        let expected: [UInt64: [LootDrop]] = [
            0: [guaranteed],
            2: [guaranteed],
            4: [guaranteed, .gold(amount: 3)],
            10: [guaranteed, .gold(amount: 3)],
            17: [guaranteed, flask],
        ]
        for (seed, drops) in expected {
            XCTAssertEqual(LootTable.drops(for: species(for: .crawler), carriedFlask: nil, seed: seed), drops,
                           "seed \(seed)")
        }
    }

    func testCatalogInvariants() {
        struct RemainsTuple: Hashable {
            let fluid: Material
            let fluidCount: Int
            let corpse: Int
            let bone: Int
        }
        let allowedFluids: Set<Material> = [.blood, .slime, .oil, .water, .acid]
        var tuples: Set<RemainsTuple> = []
        for entry in speciesCatalog {
            tuples.insert(RemainsTuple(fluid: entry.deathFluid, fluidCount: entry.bloodCellCount,
                                       corpse: entry.corpseCellCount, bone: entry.boneGibCount))
            XCTAssertLessThanOrEqual(entry.bloodCellCount + entry.corpseCellCount + entry.boneGibCount,
                                     CreatureRemains.maxCellsPerDeath, "\(entry.id) remains exceed the cap")
            XCTAssertTrue(allowedFluids.contains(entry.deathFluid), "\(entry.id) death fluid \(entry.deathFluid)")
            XCTAssertLessThanOrEqual(entry.lootTable.rolls, LootTable.maxDropsPerDeath, "\(entry.id) rolls")

            var fills: [FlaskFill] = []
            if let carried = entry.carriedFlask {
                fills.append(carried)
            }
            for lootEntry in entry.lootTable.entries {
                XCTAssertGreaterThan(lootEntry.weight, 0, "\(entry.id) loot weight")
                if case .flask(let fill) = lootEntry.drop {
                    fills.append(fill)
                }
            }
            for fill in fills {
                XCTAssertTrue(Flask.isCollectible(fill.material), "\(entry.id) flask \(fill.material)")
                XCTAssertTrue((1...16).contains(fill.cells), "\(entry.id) flask cells \(fill.cells)")
            }
        }
        XCTAssertGreaterThanOrEqual(tuples.count, 4, "species remains must be distinct")
    }

    /// The crawler with only gold and loot replaced.
    private func makeSpecies(goldDropCount: Int, lootTable: LootTable) -> CreatureSpecies {
        let base = species(for: .crawler)
        return CreatureSpecies(
            id: "loot_test",
            width: base.width, height: base.height, maxHealth: base.maxHealth, moveInterval: base.moveInterval,
            detectionRadius: base.detectionRadius, loseInterestRadius: base.loseInterestRadius,
            biteHitPoints: base.biteHitPoints, bitePauseTicks: base.bitePauseTicks,
            materialDamageCooldown: base.materialDamageCooldown,
            explosionDamage: base.explosionDamage, explosionRadius: base.explosionRadius,
            explosionPower: base.explosionPower,
            projectileDamage: base.projectileDamage, shotHitPoints: base.shotHitPoints,
            bloodCellCount: base.bloodCellCount, goldDropCount: goldDropCount,
            movementMode: base.movementMode, attackMode: base.attackMode,
            attackCooldown: base.attackCooldown, windUpTicks: base.windUpTicks, dashDistance: base.dashDistance,
            projectileBlueprintId: nil, healAmount: 0, fleeHealthThreshold: 0.0,
            defenseProfile: base.defenseProfile, lootTable: lootTable, spawnTags: base.spawnTags,
            paletteKey: base.paletteKey,
            digPower: 0, segmentCount: 0,
            splitProfile: nil
        )
    }
}

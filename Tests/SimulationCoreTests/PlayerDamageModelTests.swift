/// Rules of damage to the player: material contact, bites, explosions, falling
/// ice, falls, creature shots, and the first death cause being final.
@testable import SimulationCore
import XCTest

final class PlayerDamageModelTests: XCTestCase {
    /// Player position in the authored worlds; the body is x 20...24, y 10...18,
    /// above the exit band so the level never completes.
    private let spawn = CellPosition(x: 20, y: 10)

    private var bodyRows: Range<Int> { spawn.y..<(spawn.y + FixtureCharacter.height) }

    /// A world with an indestructible floor (y 0...9) plus `cells`.
    private func makeRun(_ cells: [CellPosition: Material] = [:], playerY: Int = 10) throws -> CaveRun {
        var all = cells
        for x in 0..<64 {
            for y in 0...9 { all[CellPosition(x: x, y: y)] = .sanctuaryWall }
        }
        return try CaveRun.authored(seed: 7, width: 64, height: 96, cells: all,
                                    playerPosition: CellPosition(x: spawn.x, y: playerY))
    }

    /// A walled shaft filled with `material` well above the player's head.
    private func makeTank(_ material: Material) throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for y in spawn.y...35 {
            cells[CellPosition(x: 17, y: y)] = .sanctuaryWall
            cells[CellPosition(x: 27, y: y)] = .sanctuaryWall
            for x in 18...26 { cells[CellPosition(x: x, y: y)] = material }
        }
        return try makeRun(cells)
    }

    /// Walls hugging a body full of blood, with `materials` in its bottom row.
    /// Lava has no empty neighbor there, so it throws no fire.
    private func makeSlot(_ materials: [Material]) throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for y in bodyRows {
            cells[CellPosition(x: spawn.x - 1, y: y)] = .sanctuaryWall
            cells[CellPosition(x: spawn.x + FixtureCharacter.width, y: y)] = .sanctuaryWall
            for x in spawn.x..<(spawn.x + FixtureCharacter.width) {
                cells[CellPosition(x: x, y: y)] = .blood
            }
        }
        for (offset, material) in materials.enumerated() {
            cells[CellPosition(x: spawn.x + 2 + offset, y: spawn.y)] = material
        }
        return try makeRun(cells)
    }

    private func hazardCells(of run: CaveRun) -> (lava: Int, acid: Int, fire: Int) {
        CaveRun.hazardCellCounts(origin: run.character.position) { run.simulation.materialForGameplay(at: $0) }
    }

    private func advance(_ run: inout CaveRun, ticks: Int) throws {
        for _ in 0..<ticks { try run.advance(horizontal: 0, jump: false) }
    }

    /// One tick with every creature held on the player and unable to start an attack.
    private func stepInContact(_ run: inout CaveRun) throws {
        let anchor = run.character.position
        for index in run.creatures.indices {
            run.testMutateCreature(at: index) {
                $0.position = anchor
                $0.attackCooldownRemaining = 100
            }
        }
        try run.advance(horizontal: 0, jump: false)
    }

    private func makeBiteRun(_ kinds: [Creature.Kind]) throws -> CaveRun {
        var run = try makeRun()
        for kind in kinds {
            XCTAssertNotNil(run.addCreature(kind: kind, at: spawn), kind.rawValue)
        }
        return run
    }

    /// Health after each of the first `ticks` ticks in contact.
    private func healthInContact(_ run: inout CaveRun, ticks: Int) throws -> [Int] {
        try (0..<ticks).map { _ in
            try stepInContact(&run)
            return run.health
        }
    }

    // MARK: - Material contact

    func testSubmergedLavaKillsOnTick16() throws {
        var run = try makeTank(.lava)

        // 15 ticks of 45 lava cells at 142 plus burning's 83 leave 2_905 thousandths,
        // shown as 3; without the burning loss it would show 5.
        try advance(&run, ticks: 15)
        XCTAssertEqual(run.health, 3)
        XCTAssertEqual(run.outcome, .playing)
        try advance(&run, ticks: 1)

        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.lastDamageCause, .lava)
    }

    func testSubmergedAcidKillsOnTick10() throws {
        var run = try makeTank(.acid)

        // 9 ticks of 45 acid cells at 236 plus poison's 50 leave 3_970 thousandths,
        // shown as 4; without the poison loss it would show 5.
        try advance(&run, ticks: 9)
        XCTAssertEqual(run.health, 4)
        XCTAssertEqual(run.outcome, .playing)
        try advance(&run, ticks: 1)

        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.lastDamageCause, .acid)
    }

    func testMaterialCellThresholdAndSum() throws {
        var single = try makeSlot([.lava])
        try advance(&single, ticks: 5)
        let one = hazardCells(of: single)
        XCTAssertEqual([one.lava, one.acid, one.fire], [1, 0, 0])
        XCTAssertEqual(single.healthThousandths, 100_000)

        var pair = try makeSlot([.lava, .acid])
        try advance(&pair, ticks: 1)
        let two = hazardCells(of: pair)
        XCTAssertEqual([two.lava, two.acid, two.fire], [1, 1, 0])
        // Lava 142 and acid 236, then burning's 83 (lava) and poison's 50 (acid).
        XCTAssertEqual(pair.healthThousandths, 100_000 - 378 - 83 - 50)
    }

    func testSameMaterialCellsAddPerCell() throws {
        // Two lava cells: 284 raw plus burning's 83. Two acid cells: 472 raw plus poison's 50.
        for (materials, loss) in [([Material.acid], 0), ([.lava, .lava], 284 + 83), ([.acid, .acid], 472 + 50)] {
            var run = try makeSlot(materials)

            try advance(&run, ticks: 1)

            let cells = hazardCells(of: run)
            XCTAssertEqual(cells.lava + cells.acid, materials.count, "\(materials)")
            XCTAssertEqual(run.healthThousandths, 100_000 - loss, "\(materials)")
        }
    }

    func testFireCellCountsTowardMaterialMinimum() throws {
        var run = try makeRun([CellPosition(x: spawn.x + 2, y: spawn.y): .lava])
        try run.paint(.fire, at: CellPosition(x: spawn.x + 2, y: spawn.y + 5))

        try advance(&run, ticks: 1)

        let cells = hazardCells(of: run)
        XCTAssertEqual([cells.lava, cells.acid], [1, 0])
        XCTAssertGreaterThanOrEqual(cells.fire, 1)
        // Lava 142 and fire 33, then burning's 83 from the fire.
        XCTAssertEqual(run.healthThousandths, 100_000 - 142 - 33 - 83)
    }

    func testFireFlatRate() throws {
        for count in [1, 8] {
            var run = try makeRun()
            var health: [Int] = []
            for _ in 1...61 {
                for index in 0..<count {
                    try run.paint(.fire, at: CellPosition(x: spawn.x + (index + 2) % FixtureCharacter.width,
                                                          y: spawn.y + 1 + (index + 2) / FixtureCharacter.width))
                }
                try run.advance(horizontal: 0, jump: false)
                XCTAssertGreaterThanOrEqual(hazardCells(of: run).fire, 1, "\(count) cells")
                health.append(run.health)
            }

            // Each tick costs the flat fire 33 plus burning's 83 (potency 5 at 60 ticks
            // a second), 116 however many cells: 30 ticks 3_480, 31 ticks 3_596,
            // 61 ticks 7_076.
            XCTAssertEqual(health[29], 97, "\(count) cells")
            XCTAssertEqual(health[30], 97, "\(count) cells")
            XCTAssertEqual(health[60], 93, "\(count) cells")
            XCTAssertEqual(run.healthThousandths, 100_000 - 61 * 116, "\(count) cells")
        }
    }

    // MARK: - Bites

    func testCrawlerBitesThenPauses() throws {
        var run = try makeBiteRun([.crawler])

        let health = try healthInContact(&run, ticks: 21)

        XCTAssertEqual(health, [Int](repeating: 94, count: 20) + [88])
        XCTAssertEqual(run.lastDamageCause, .contact)
    }

    func testTwoCrawlersStack() throws {
        var run = try makeBiteRun([.crawler, .crawler])

        try stepInContact(&run)

        XCTAssertEqual(run.health, 88)
    }

    func testBerserkBiteDoubles() throws {
        var run = try makeBiteRun([.crawler])
        run.testApplyStatusToCreature(at: 0, StatusEffect(status: .berserk, remainingTicks: 120,
                                                          source: .materialFire, potency: 0))

        try stepInContact(&run)

        XCTAssertEqual(run.health, 88)
    }

    func testBlockedAttackNoBite() throws {
        var run = try makeBiteRun([.crawler])
        run.testApplyStatusToCreature(at: 0, StatusEffect(status: .frozen, remainingTicks: 120,
                                                          source: .materialWater, potency: 0))

        let health = try healthInContact(&run, ticks: 5)

        XCTAssertEqual(health, [Int](repeating: 100, count: 5))
        XCTAssertTrue(run.creatures[0].alive)
    }

    func testBitePauseRunsDownWhileFrozen() throws {
        var run = try makeBiteRun([.crawler])
        try stepInContact(&run)
        XCTAssertEqual(run.health, 94)
        XCTAssertEqual(run.creatures[0].bitePauseRemaining, 20)
        run.testApplyStatusToCreature(at: 0, StatusEffect(status: .frozen, remainingTicks: 120,
                                                          source: .materialWater, potency: 0))

        let paused = try healthInContact(&run, ticks: 5)
        XCTAssertEqual(run.creatures[0].bitePauseRemaining, 15)
        let expired = try healthInContact(&run, ticks: 20)

        // The pause is over, but a frozen creature neither bites nor restarts it.
        XCTAssertEqual(paused + expired, [Int](repeating: 94, count: 25))
        XCTAssertEqual(run.creatures[0].bitePauseRemaining, 0)
        XCTAssertNotNil(run.creatures[0].statuses[.frozen])

        run.testMutateCreature(at: 0) { $0.statuses.remove(.frozen) }
        try stepInContact(&run)

        XCTAssertEqual(run.health, 88)
        XCTAssertEqual(run.creatures[0].bitePauseRemaining, 20)
    }

    func testWormBitesOncePerPause() throws {
        var run = try makeBiteRun([.largeWorm])

        let health = try healthInContact(&run, ticks: 31)

        XCTAssertEqual(health, [Int](repeating: 83, count: 30) + [66])
    }

    func testZeroBiteSpeciesHarmless() throws {
        let harmless = Creature.Kind.allCases.filter { species(for: $0).biteHitPoints == 0 }
        XCTAssertFalse(harmless.isEmpty)
        for kind in harmless {
            var run = try makeBiteRun([kind])

            let health = try healthInContact(&run, ticks: 25)

            XCTAssertEqual(health, [Int](repeating: 100, count: 25), kind.rawValue)
            XCTAssertTrue(run.creatures[0].alive, kind.rawValue)
        }
    }

    // MARK: - Explosions

    private func healthAfterBlasts(_ blasts: [(center: CellPosition, radius: Int)]) throws -> Int {
        var run = try makeRun()
        run.testInjectDamage(projectilePaths: [], explosions: blasts.map {
            ExplosionDamageEvent(center: $0.center, power: 1, radius: $0.radius, tick: 1)
        })
        run.advanceCreatures()
        return run.health
    }

    func testExplosionFlatRadiusRule() throws {
        // Three cells right of the body's last column.
        let near = CellPosition(x: spawn.x + FixtureCharacter.width + 2, y: spawn.y)

        XCTAssertEqual(try healthAfterBlasts([(near, 3)]), 82)
        XCTAssertEqual(try healthAfterBlasts([(near, 8)]), 55)
        XCTAssertEqual(try healthAfterBlasts([(near, 12)]), 55)
        XCTAssertEqual(try healthAfterBlasts([(near, 2)]), 100)
        XCTAssertEqual(try healthAfterBlasts([(near, 3), (near, 8)]), 37)
        XCTAssertEqual(try healthAfterBlasts([(spawn, 0)]), 100)
        // Three cells out both ways is beyond radius 3: the shape is a disk.
        let corner = CellPosition(x: near.x, y: bodyRows.upperBound + 2)
        XCTAssertEqual(try healthAfterBlasts([(corner, 3)]), 100)
    }

    func testBlastHurtsThroughAdvanceWithoutCreatures() throws {
        var run = try makeRun()
        XCTAssertTrue(try run.enqueuePaintedBlast(center: CellPosition(x: spawn.x + 2, y: spawn.y), radius: 3))

        try advance(&run, ticks: 1)

        XCTAssertTrue(run.creatures.isEmpty)
        XCTAssertEqual(run.health, 82)
        XCTAssertEqual(run.lastDamageCause, .explosion)
    }

    /// Gunpowder in a row on the floor. Its blasts have radius 3, so with the
    /// cells 3 apart each one sets off the next, and all of them reach the body.
    private func makeGunpowderRow(_ columns: [Int]) throws -> CaveRun {
        var run = try makeRun(Dictionary(uniqueKeysWithValues: columns.map {
            (CellPosition(x: $0, y: spawn.y), Material.gunpowder)
        }))
        // Keeps the fire the blasts leave out of the expected health.
        run.character.perkFireImmunity = true
        return run
    }

    // Copies of a run share chunk contents, so a probe that advances the
    // simulation alone needs a world built on its own, not a copy.

    func testEachExplosionOfAChainHurtsOnce() throws {
        func makeChain() throws -> CaveRun {
            var run = try makeGunpowderRow([20, 23])
            XCTAssertTrue(try run.enqueuePaintedBlast(center: CellPosition(x: 17, y: spawn.y), radius: 3))
            return run
        }
        var probe = try makeChain()
        try probe.testAdvanceSimulation()
        XCTAssertEqual(probe.simulation.explosionDamageEvents.map(\.center.x), [17, 20, 23])

        var run = try makeChain()
        try advance(&run, ticks: 1)
        XCTAssertEqual(run.healthThousandths, 100_000 - 3 * 18_000)
        XCTAssertEqual(run.lastDamageCause, .explosion)

        try advance(&run, ticks: 10)
        XCTAssertEqual(run.healthThousandths, 100_000 - 3 * 18_000, "no blast is applied twice")
    }

    /// The same for the chain a projectile's blast starts, drained after the
    /// projectile pass rather than after the material pass.
    func testEachExplosionOfAProjectileChainHurtsOnce() throws {
        let bomb = try XCTUnwrap(RecipeRegistry.blueprintById["bomb"])
        func makeChain() throws -> CaveRun {
            var run = try makeGunpowderRow([22, 23, 24, 25])
            // Straight down onto the gunpowder: a blast centered in the
            // indestructible floor would reach nothing.
            run.castSpell(blueprint: bomb, origin: CellPosition(x: 25, y: spawn.y + 6),
                          toward: CellPosition(x: 25, y: spawn.y))
            return run
        }
        var probe = try makeChain()
        var run = try makeChain()
        var blastTicks: [[Int]] = []
        var health: [Int] = []

        for _ in 0..<20 {
            try probe.testAdvanceSimulation()
            if !probe.simulation.explosionDamageEvents.isEmpty {
                blastTicks.append(probe.simulation.explosionDamageEvents.map(\.center.x))
            }
            try advance(&run, ticks: 1)
            health.append(run.healthThousandths)
        }

        XCTAssertEqual(blastTicks.count, 1, "one tick of blasts: \(blastTicks)")
        // Every center is within one radius of the body, so each blast counts.
        let blasts = blastTicks.first?.count ?? 0
        XCTAssertGreaterThanOrEqual(blasts, 3, "bomb and at least two chained blasts: \(blastTicks)")
        XCTAssertEqual(min(45, 6 * bomb.explosionRadius), 24)
        let bombDamage = min(45, 6 * bomb.explosionRadius) * 1000
        XCTAssertEqual(Set(health), [100_000, 100_000 - bombDamage - (blasts - 1) * 18_000], "\(blastTicks)")
    }

    // MARK: - Falling ice and falls

    func testSingleFallingIcePieceHurtsOnce() throws {
        var run = try makeRun()
        run.biomeHazards = [BiomeHazard(id: 1, kind: .fallingIce,
                                        position: CellPosition(x: spawn.x + 2, y: bodyRows.upperBound),
                                        size: CellPosition(x: 1, y: 1), fallSpeed: 1, damage: 1)]

        try advance(&run, ticks: 10)

        XCTAssertEqual(run.healthThousandths, 90_000)
    }

    func testFallAndHazardOfOneTickBothApply() throws {
        var probe = try makeRun(playerY: 60)
        try advance(&probe, ticks: 120)
        let fallThousandths = 100_000 - probe.healthThousandths
        XCTAssertGreaterThan(fallThousandths, 0)

        // A walled acid pool one cell deep, entered only by the landing.
        var cells: [CellPosition: Material] = [
            CellPosition(x: spawn.x - 1, y: spawn.y): .sanctuaryWall,
            CellPosition(x: spawn.x + FixtureCharacter.width, y: spawn.y): .sanctuaryWall,
        ]
        for x in spawn.x..<(spawn.x + FixtureCharacter.width) {
            cells[CellPosition(x: x, y: spawn.y)] = .acid
        }
        var run = try makeRun(cells, playerY: 60)
        for _ in 0..<120 where run.healthThousandths == 100_000 {
            try advance(&run, ticks: 1)
        }

        XCTAssertTrue(run.character.landedThisTick)
        let acid = hazardCells(of: run).acid
        XCTAssertGreaterThanOrEqual(acid, 2)
        // Poison's 50 of that tick comes after the acid and before the fall.
        XCTAssertEqual(run.healthThousandths, 100_000 - fallThousandths - acid * 236 - 50)
        XCTAssertEqual(run.lastDamageCause, .fallDamage)
    }

    // MARK: - Immunity and sanctuary

    func testImmunityPerksBlockTheirDamage() throws {
        var burning = try makeTank(.lava)
        XCTAssertTrue(burning.selectPerk(.fireImmunity))
        try advance(&burning, ticks: 20)
        XCTAssertGreaterThanOrEqual(hazardCells(of: burning).lava, 2)
        XCTAssertEqual(burning.healthThousandths, 100_000)

        func makeBlasted() throws -> CaveRun {
            var run = try makeRun()
            XCTAssertTrue(run.selectPerk(.explosionImmunity))
            XCTAssertTrue(try run.enqueuePaintedBlast(center: CellPosition(x: spawn.x + 2, y: spawn.y), radius: 3))
            return run
        }
        var probe = try makeBlasted()
        var blasted = try makeBlasted()
        try probe.testAdvanceSimulation()
        XCTAssertEqual(probe.simulation.explosionDamageEvents.count, 1)
        try advance(&blasted, ticks: 1)
        XCTAssertNotEqual(blasted.lastDamageCause, .explosion)
        XCTAssertEqual(blasted.health, 100)
    }

    func testSanctuaryTakesNoDamage() throws {
        func makeHazardousSanctuary() throws -> CaveRun {
            var run = try makeRun()
            run.levelComplete = true
            var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: ["firebolt"]))
            XCTAssertNotEqual(sanctuary.sanctuaryState, .notInSanctuary)
            sanctuary.testSetHealth(50)
            let origin = sanctuary.character.position
            for offset in 0..<FixtureCharacter.width {
                try sanctuary.paint(.lava, at: CellPosition(x: origin.x + offset, y: origin.y + 4))
            }
            XCTAssertTrue(try sanctuary.enqueuePaintedBlast(center: CellPosition(x: origin.x, y: origin.y + 8),
                                                            radius: 1))
            return sanctuary
        }
        var probe = try makeHazardousSanctuary()
        var sanctuary = try makeHazardousSanctuary()
        try probe.testAdvanceSimulation()
        XCTAssertEqual(probe.simulation.explosionDamageEvents.count, 1)
        XCTAssertGreaterThanOrEqual(hazardCells(of: probe).lava, 2)

        try advance(&sanctuary, ticks: 1)

        XCTAssertEqual(sanctuary.healthThousandths, 50_000)
    }

    func testFallingIceTenPerPiece() throws {
        var run = try makeRun()
        run.biomeHazards = [1, 3].map { offset in
            BiomeHazard(id: UInt64(offset), kind: .fallingIce,
                        position: CellPosition(x: spawn.x + offset, y: bodyRows.upperBound),
                        size: CellPosition(x: 1, y: 1), fallSpeed: 1, damage: 1)
        }

        try advance(&run, ticks: 1)

        XCTAssertEqual(run.health, 80)
        XCTAssertEqual(run.lastDamageCause, .fallingIce)
    }

    func testLethalFallAfterPreviousHit() throws {
        var probe = try makeRun(playerY: 60)
        try advance(&probe, ticks: 120)
        let fallDamage = 100 - probe.health
        XCTAssertGreaterThan(fallDamage, 0)

        var timing = try makeRun(playerY: 60)
        var ticksToLand = 0
        while !timing.character.landedThisTick, ticksToLand < 120 {
            try advance(&timing, ticks: 1)
            ticksToLand += 1
        }
        XCTAssertTrue(timing.character.landedThisTick)

        // The hit lands on the tick before the landing tick.
        var run = try makeRun(playerY: 60)
        try advance(&run, ticks: ticksToLand - 1)
        run.damagePlayer(thousandths: (100 - fallDamage) * 1000, cause: .contact)
        XCTAssertEqual(run.health, fallDamage)
        try advance(&run, ticks: 1)

        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.lastDamageCause, .fallDamage)
    }

    // MARK: - Death

    func testNoChangeAfterDeath() throws {
        var run = try makeTank(.lava)
        XCTAssertNotNil(run.addCreature(kind: .crawler, at: spawn))
        run.testMutateCreature(at: 0) { $0.damageCooldown = 100 }
        run.testAppendPickup(.gold(amount: 5), at: spawn)
        run.testSetHealth(1)
        let pickups = run.pickups
        let gold = run.runGold

        try stepInContact(&run)

        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.lastDamageCause, .contact)
        XCTAssertEqual(run.pickups, pickups)
        XCTAssertEqual(run.runGold, gold)
        XCTAssertFalse(run.levelComplete)

        run.damagePlayer(thousandths: 1_000, cause: .lava)
        run.killPlayer(cause: .fallDamage)
        XCTAssertEqual(run.lastDamageCause, .contact)
    }

    // MARK: - Creature shots

    private let turretShot = ProjectileOwner.creature(id: 9, kind: .turretmoth)

    /// Fires a creature-owned firebolt (one cell per tick) rightward through the
    /// player into a wall just past the body.
    private func fireThroughPlayer() throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for y in bodyRows {
            cells[CellPosition(x: spawn.x + FixtureCharacter.width, y: y)] = .sanctuaryWall
        }
        var run = try makeRun(cells)
        // Keeps the fire the firebolt leaves in the body out of the expected health:
        // burning from it would cost about 1.4 HP over the 20 ticks.
        run.character.perkFireImmunity = true
        let id = try XCTUnwrap(species(for: .turretmoth).projectileBlueprintId)
        let blueprint = try XCTUnwrap(RecipeRegistry.blueprintById[id])
        let owner = turretShot
        let height = spawn.y + 3
        let originX = spawn.x - 5
        run.mutateSimulation {
            _ = $0.spawnProjectile(blueprint: blueprint,
                                   origin: CellPosition(x: originX, y: height),
                                   target: CellPosition(x: originX + 25, y: height), owner: owner)
        }
        return run
    }

    func testCreatureShotHurtsOnceAcrossImpactTick() throws {
        var run = try fireThroughPlayer()
        let body = Set(run.character.bodyCells)
        var ticksInBody = 0
        var wasInBody = false
        var impactStartedInBody = false
        var firstDamageCause: CaveRun.DamageCause?

        for _ in 0..<20 {
            try run.advance(horizontal: 0, jump: false)
            // The impact tick's path starts where the shot sat a tick earlier.
            if wasInBody, run.simulation.projectiles.isEmpty { impactStartedInBody = true }
            wasInBody = run.simulation.projectiles.contains {
                body.contains(CellPosition(x: Int($0.position.x >> 8), y: Int($0.position.y >> 8)))
            }
            if wasInBody { ticksInBody += 1 }
            if firstDamageCause == nil, run.health < 100 { firstDamageCause = run.lastDamageCause }
        }

        XCTAssertGreaterThanOrEqual(ticksInBody, 2)
        XCTAssertTrue(impactStartedInBody, "the impact tick's path no longer reached the body")
        XCTAssertEqual(firstDamageCause, .creatureProjectile)
        // One hit of 14; the impact's fire only adds fractions of a point.
        XCTAssertEqual(run.health, 86)
    }

    func testCreatureShotAfterShooterRemoved() throws {
        var run = try makeRun()
        // One tick records the body that shots are tested against.
        try advance(&run, ticks: 1)
        XCTAssertTrue(run.creatures.isEmpty)
        run.testInjectDamage(projectilePaths: [(projectileId: 1, cells: [spawn], damageType: .fire,
                                                damageBonus: 0, owner: turretShot)],
                             explosions: [])

        run.advanceCreatures()

        XCTAssertEqual(run.health, 86)
        XCTAssertEqual(run.lastDamageCause, .creatureProjectile)
    }
}

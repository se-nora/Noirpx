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

        try advance(&run, ticks: 15)
        XCTAssertEqual(run.health, 5)
        XCTAssertEqual(run.outcome, .playing)
        try advance(&run, ticks: 1)

        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.lastDamageCause, .lava)
    }

    func testSubmergedAcidKillsOnTick10() throws {
        var run = try makeTank(.acid)

        try advance(&run, ticks: 9)
        XCTAssertEqual(run.health, 5)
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
        XCTAssertEqual(pair.healthThousandths, 100_000 - 378)
    }

    func testFireCellCountsTowardMaterialMinimum() throws {
        var run = try makeRun([CellPosition(x: spawn.x + 2, y: spawn.y): .lava])
        try run.paint(.fire, at: CellPosition(x: spawn.x + 2, y: spawn.y + 5))

        try advance(&run, ticks: 1)

        let cells = hazardCells(of: run)
        XCTAssertEqual([cells.lava, cells.acid], [1, 0])
        XCTAssertGreaterThanOrEqual(cells.fire, 1)
        XCTAssertEqual(run.healthThousandths, 100_000 - 142 - 33)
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

            XCTAssertEqual(health[29], 100, "\(count) cells")
            XCTAssertEqual(health[30], 99, "\(count) cells")
            XCTAssertEqual(health[60], 98, "\(count) cells")
            XCTAssertEqual(run.healthThousandths, 100_000 - 61 * 33, "\(count) cells")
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

    // MARK: - Falling ice and falls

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

        var run = try makeRun(playerY: 60)
        run.damagePlayer(thousandths: (100 - fallDamage) * 1000, cause: .contact)
        XCTAssertEqual(run.health, fallDamage)
        try advance(&run, ticks: 120)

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
                             explosion: nil)

        run.advanceCreatures()

        XCTAssertEqual(run.health, 86)
        XCTAssertEqual(run.lastDamageCause, .creatureProjectile)
    }
}

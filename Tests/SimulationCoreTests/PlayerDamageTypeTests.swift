import WorldTestSupport
import XCTest
@testable import SimulationCore

/// Every player `DamageCause` maps to a `DamageType`, and `CaveRun.lastDamageType`
/// follows the cause of the most recent applied hit. The type is observation
/// only: it changes no amount and applies no status.
final class PlayerDamageTypeTests: XCTestCase {

    // MARK: - Fixtures (copied: the originals are private to their test files)

    /// Fills the character's body cells with `material` (CaveRunTests hazard tests).
    private func paintBody(_ material: Material, of run: inout CaveRun) throws {
        let p = run.character.position
        for y in p.y..<(p.y + FixtureCharacter.height) {
            for x in p.x..<(p.x + FixtureCharacter.width) {
                try run.paint(material, at: CellPosition(x: x, y: y))
            }
        }
    }

    /// Where `authoredRun` puts the player, above its indestructible floor.
    private let spawn = CellPosition(x: 20, y: 10)

    /// A world with an indestructible floor (y 0...9) plus `cells`, high enough
    /// above the exit band that the level never completes (PlayerDamageModelTests).
    private func authoredRun(_ cells: [CellPosition: Material] = [:]) throws -> CaveRun {
        var all = cells
        for x in 0..<64 {
            for y in 0...9 { all[CellPosition(x: x, y: y)] = .sanctuaryWall }
        }
        return try CaveRun.authored(seed: 7, width: 64, height: 96, cells: all, playerPosition: spawn)
    }

    /// Floor whose top surface is y = -2 (standing y = -1), spanning x -30...30,
    /// with the character starting at `characterY` (PlayerHealthFallDamageTests).
    private func floorRun(characterY: Int) throws -> CaveRun {
        let seed: UInt64 = DailyWorld.seed
        let generator = CaveWorldGenerator(seed: seed, width: 128, height: 64)
        let world = generator.generate()
        var simulation = Simulation(seed: seed)
        for x in -30...30 {
            try simulation.enqueue(.init(tick: 1, position: CellPosition(x: x, y: -2), material: .solid))
        }
        try simulation.advance()
        return CaveRun(
            seed: seed, size: CaveWorldSize(width: 128, height: 64),
            world: world, character: FixtureCharacter(position: CellPosition(x: 0, y: characterY)),
            outcome: .playing, simulation: simulation, fallLimit: -1_000
        )
    }

    private func advanceUntilLanding(_ run: inout CaveRun, maxTicks: Int = 400) throws {
        for _ in 0..<maxTicks {
            try run.advance(horizontal: 0, jump: false)
            if run.character.landedThisTick { return }
            if run.outcome != .playing { break }
        }
        XCTFail("no landing within \(maxTicks) ticks")
    }

    /// A painted radius-3 blast two cells beside the body: 18 hit points when it reaches.
    private func blastedRun(perks: [PerkType] = []) throws -> CaveRun {
        var run = try authoredRun()
        for perk in perks { XCTAssertTrue(run.selectPerk(perk)) }
        XCTAssertTrue(try run.enqueuePaintedBlast(center: CellPosition(x: spawn.x + 2, y: spawn.y), radius: 3))
        return run
    }

    /// Fires a creature-owned firebolt rightward through the player into a wall
    /// just past the body. Fire immunity keeps the fire the impact leaves out of
    /// the damage causes (PlayerDamageModelTests).
    private func creatureShotRun() throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for y in spawn.y..<(spawn.y + FixtureCharacter.height) {
            cells[CellPosition(x: spawn.x + FixtureCharacter.width, y: y)] = .sanctuaryWall
        }
        var run = try authoredRun(cells)
        run.character.perkFireImmunity = true
        let id = try XCTUnwrap(species(for: .turretmoth).projectileBlueprintId)
        let blueprint = try XCTUnwrap(RecipeRegistry.blueprintById[id])
        let height = spawn.y + 3
        let originX = spawn.x - 5
        run.mutateSimulation {
            _ = $0.spawnProjectile(blueprint: blueprint,
                                   origin: CellPosition(x: originX, y: height),
                                   target: CellPosition(x: originX + 25, y: height),
                                   owner: .creature(id: 9, kind: .turretmoth))
        }
        return run
    }

    /// A crawler held on the player and unable to start an attack, so it bites
    /// once in the first tick (PlayerDamageModelTests).
    private func crawlerOnPlayerRun(perks: [PerkType] = []) throws -> CaveRun {
        var run = try authoredRun()
        for perk in perks { XCTAssertTrue(run.selectPerk(perk)) }
        XCTAssertNotNil(run.addCreature(kind: .crawler, at: spawn))
        let anchor = run.character.position
        for index in run.creatures.indices {
            run.testMutateCreature(at: index) {
                $0.position = anchor
                $0.attackCooldownRemaining = 100
            }
        }
        return run
    }

    private let expectedTypes: [CaveRun.DamageCause: DamageType] = [
        .fire: .fire,
        .lava: .fire,
        .acid: .acid,
        .explosion: .explosive,
        .poison: .poison,
        .contact: .physical,
        .fallDamage: .physical,
        .fellBelowLimit: .physical,
        .fallingIce: .physical,
        .creatureProjectile: .physical,
    ]

    // MARK: - Mapping

    func testEveryDamageCauseMapsToExpectedDamageType() {
        XCTAssertEqual(Set(CaveRun.DamageCause.allCases), Set(expectedTypes.keys))
        for cause in CaveRun.DamageCause.allCases {
            XCTAssertEqual(cause.damageType, expectedTypes[cause], "\(cause)")
        }
    }

    func testLastDamageTypeIsNilOnFreshRun() throws {
        let run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        XCTAssertNil(run.lastDamageCause)
        XCTAssertNil(run.lastDamageType)
    }

    // MARK: - Damage sink

    func testFiveHitPointsCostFiveForEveryCauseAndRecordTheType() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        for cause in CaveRun.DamageCause.allCases {
            var run = base
            run.damagePlayer(thousandths: 5_000, cause: cause)
            XCTAssertEqual(run.health, run.maxHealth - 5, "\(cause)")
            XCTAssertEqual(run.lastDamageCause, cause, "\(cause)")
            XCTAssertEqual(run.lastDamageType, expectedTypes[cause], "\(cause)")
            XCTAssertEqual(run.outcome, .playing, "\(cause)")
            XCTAssertNil(run.causeOfDeath, "\(cause)")
        }
    }

    func testLaterDifferentCauseHitOverwritesLastDamageType() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        run.damagePlayer(thousandths: 5_000, cause: .fire)
        XCTAssertEqual(run.lastDamageType, .fire)
        run.damagePlayer(thousandths: 5_000, cause: .explosion)
        XCTAssertEqual(run.lastDamageType, .explosive)
        run.damagePlayer(thousandths: 5_000, cause: .acid)
        XCTAssertEqual(run.lastDamageType, .acid)
        run.damagePlayer(thousandths: 5_000, cause: .poison)
        XCTAssertEqual(run.lastDamageType, .poison)
    }

    func testLethalHitClampsAtZeroAndRecordsCauseAndType() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        for cause in CaveRun.DamageCause.allCases {
            var run = base
            run.damagePlayer(thousandths: 1_000_000, cause: cause)
            XCTAssertEqual(run.healthThousandths, 0, "\(cause)")
            XCTAssertEqual(run.outcome, .died, "\(cause)")
            XCTAssertEqual(run.causeOfDeath, cause, "\(cause)")
            XCTAssertEqual(run.lastDamageType, expectedTypes[cause], "\(cause)")
        }
    }

    func testZeroAmountAndDamageAfterDeathLeaveTheTypeUnchanged() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        run.damagePlayer(thousandths: 0, cause: .acid)
        XCTAssertNil(run.lastDamageType)

        run.damagePlayer(thousandths: 1_000_000, cause: .lava)
        XCTAssertEqual(run.lastDamageType, .fire)
        run.damagePlayer(thousandths: 1_000, cause: .explosion)
        XCTAssertEqual(run.lastDamageCause, .lava)
        XCTAssertEqual(run.lastDamageType, .fire)
        XCTAssertEqual(run.causeOfDeath, .lava)
    }

    func testTheTypeAddsNothingToTheSessionDigest() throws {
        // Same health loss, different causes and types: the digest holds health, not the cause.
        let base = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        var fire = base
        var acid = base
        fire.damagePlayer(thousandths: 5_000, cause: .fire)
        acid.damagePlayer(thousandths: 5_000, cause: .acid)
        XCTAssertNotEqual(fire.lastDamageType, acid.lastDamageType)
        XCTAssertEqual(fire.sessionDigest, acid.sessionDigest)
    }

    // MARK: - Real call sites through advance

    func testFellBelowLimitDeathReportsPhysical() throws {
        let seed: UInt64 = DailyWorld.seed
        let generator = CaveWorldGenerator(seed: seed, width: 128, height: 64)
        let world = generator.generate()
        var simulation = Simulation(seed: seed)
        try generator.stamp(into: &simulation, tick: 1)
        try simulation.advance()
        let fallLimit = world.extents.minY - 4
        var run = CaveRun(
            seed: seed, size: CaveWorldSize(width: 128, height: 64),
            world: world, character: FixtureCharacter(position: CellPosition(x: world.spawn.x, y: fallLimit)),
            outcome: .playing, simulation: simulation, fallLimit: fallLimit
        )
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.causeOfDeath, .fellBelowLimit)
        XCTAssertEqual(run.lastDamageCause, .fellBelowLimit)
        XCTAssertEqual(run.lastDamageType, .physical)
    }

    func testBurningMaterialsReportFireType() throws {
        // Burning's loss follows the raw damage of the same tick and carries `.fire`.
        for material in [Material.fire, .lava] {
            var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, modifiers: .pacifist)
            try paintBody(material, of: &run)
            try run.advance(horizontal: 0, jump: false)
            XCTAssertLessThan(run.healthThousandths, run.maxHealth * 1000, "\(material)")
            XCTAssertEqual(run.lastDamageCause, .fire, "\(material)")
            XCTAssertEqual(run.lastDamageType, .fire, "\(material)")
        }
    }

    func testAcidReportsPoisonTypeAfterTheTickAndAcidTypeOnALethalHit() throws {
        // Poison's loss follows the raw damage of the same tick and carries `.poison`.
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, modifiers: .pacifist)
        try paintBody(.acid, of: &run)
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.lastDamageCause, .poison)
        XCTAssertEqual(run.lastDamageType, .poison)

        // At 1 HP the raw acid step kills before any status loss.
        var lethal = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, modifiers: .pacifist)
        lethal.testSetHealth(1)
        try paintBody(.acid, of: &lethal)
        try lethal.advance(horizontal: 0, jump: false)
        XCTAssertEqual(lethal.outcome, .died)
        XCTAssertEqual(lethal.causeOfDeath, .acid)
        XCTAssertEqual(lethal.lastDamageType, .acid)
    }

    func testLavaReportsFireTypeOnALethalHit() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, modifiers: .pacifist)
        run.testSetHealth(1)
        try paintBody(.lava, of: &run)
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.causeOfDeath, .lava)
        XCTAssertEqual(run.lastDamageType, .fire)
    }

    func testPlayerStatusLossesReportTheirTypes() throws {
        let cases: [(CreatureStatus, StatusSource, CaveRun.DamageCause, DamageType)] = [
            (.burning, .materialFire, .fire, .fire),
            (.poisoned, .materialAcid, .poison, .poison),
        ]
        for (status, source, cause, type) in cases {
            var run = try authoredRun()
            XCTAssertTrue(run.applyPlayerStatus(
                StatusEffect(status: status, remainingTicks: 60, source: source, potency: 30)))
            XCTAssertNil(run.lastDamageType, "\(status)")
            try run.advance(horizontal: 0, jump: false)
            XCTAssertEqual(run.healthThousandths, 100_000 - 500, "\(status)")
            XCTAssertEqual(run.lastDamageCause, cause, "\(status)")
            XCTAssertEqual(run.lastDamageType, type, "\(status)")
        }
    }

    func testBlastThroughAdvanceReportsExplosiveType() throws {
        var run = try blastedRun()
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.health, run.maxHealth - 18)
        XCTAssertEqual(run.lastDamageCause, .explosion)
        XCTAssertEqual(run.lastDamageType, .explosive)
    }

    func testCreatureBiteThroughAdvanceReportsPhysicalType() throws {
        var run = try crawlerOnPlayerRun()
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.health, run.maxHealth - species(for: .crawler).biteHitPoints)
        XCTAssertEqual(run.lastDamageCause, .contact)
        XCTAssertEqual(run.lastDamageType, .physical)
    }

    func testCreatureShotThroughAdvanceReportsPhysicalType() throws {
        var run = try creatureShotRun()
        for _ in 0..<20 { try run.advance(horizontal: 0, jump: false) }
        XCTAssertEqual(run.health, run.maxHealth - species(for: .turretmoth).shotHitPoints)
        XCTAssertEqual(run.lastDamageCause, .creatureProjectile)
        XCTAssertEqual(run.lastDamageType, .physical)
    }

    func testLandingFallThroughAdvanceReportsPhysicalType() throws {
        var run = try floorRun(characterY: 60)
        try advanceUntilLanding(&run)
        let expected = CaveRun.fallDamage(fallDistanceCells: 59)
        XCTAssertEqual(expected, 7)
        XCTAssertEqual(run.health, run.maxHealth - expected)
        XCTAssertEqual(run.lastDamageCause, .fallDamage)
        XCTAssertEqual(run.lastDamageType, .physical)
    }

    // MARK: - Blocked hits leave the type unchanged

    func testFireImmunityInFireLavaAcidLeavesLastDamageTypeNil() throws {
        for material in [Material.fire, .lava, .acid] {
            var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, modifiers: .pacifist)
            XCTAssertTrue(run.selectPerk(.fireImmunity))
            try paintBody(material, of: &run)
            try run.advance(horizontal: 0, jump: false)
            XCTAssertEqual(run.health, run.maxHealth, "\(material)")
            XCTAssertNil(run.lastDamageCause, "\(material)")
            XCTAssertNil(run.lastDamageType, "\(material)")
            // Control: the sink still records an applied hit afterwards.
            run.damagePlayer(thousandths: 1_000, cause: .explosion)
            XCTAssertEqual(run.lastDamageType, .explosive, "\(material)")
        }
    }

    func testExplosionImmunityLeavesLastDamageTypeNil() throws {
        var probe = try blastedRun(perks: [.explosionImmunity])
        try probe.testAdvanceSimulation()
        XCTAssertEqual(probe.simulation.explosionDamageEvents.count, 1, "the blast happened")

        var run = try blastedRun(perks: [.explosionImmunity])
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.health, run.maxHealth)
        XCTAssertNil(run.lastDamageCause)
        XCTAssertNil(run.lastDamageType)
        run.damagePlayer(thousandths: 1_000, cause: .contact)
        XCTAssertEqual(run.lastDamageType, .physical)
    }

    func testMeleeImmunityLeavesLastDamageTypeNil() throws {
        var run = try crawlerOnPlayerRun(perks: [.meleeImmunity])
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.health, run.maxHealth)
        XCTAssertNil(run.lastDamageType)
    }

    // MARK: - Level instances

    func testLastDamageTypeCarriesAcrossLevelsAndTheSanctuary() throws {
        // Health, causes and perks follow the run into the next level, with or
        // without a sanctuary in between.
        var direct = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, modifiers: [.pacifist, .noSanctuary])
        direct.damagePlayer(thousandths: 5_000, cause: .fire)
        direct.levelComplete = true
        let next = try XCTUnwrap(direct.nextLevel(unlockedSpellIds: []))
        XCTAssertEqual(next.lastDamageCause, .fire)
        XCTAssertEqual(next.lastDamageType, .fire)
        XCTAssertEqual(next.health, direct.health)

        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, modifiers: .pacifist)
        run.damagePlayer(thousandths: 5_000, cause: .acid)
        run.levelComplete = true
        var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        XCTAssertEqual(sanctuary.lastDamageType, .acid)
        let after = try XCTUnwrap(sanctuary.exitSanctuary())
        XCTAssertEqual(after.lastDamageType, .acid)
    }

    // MARK: - Determinism and saves

    private struct Sample: Equatable {
        let health: Int
        let lastDamageCause: CaveRun.DamageCause?
        let lastDamageType: DamageType?
        let sessionDigest: UInt64
    }

    private let schedule: [Int: CaveRun.DamageCause] = [0: .fire, 31: .acid, 62: .explosion, 93: .contact]

    private func scriptedRun() throws -> CaveRun {
        try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, modifiers: .pacifist)
    }

    private func step(_ run: inout CaveRun, _ i: Int) throws -> Sample {
        if let cause = schedule[i] {
            run.damagePlayer(thousandths: 5_000, cause: cause)
        }
        try run.advance(horizontal: 0, jump: false)
        return Sample(health: run.health, lastDamageCause: run.lastDamageCause,
                      lastDamageType: run.lastDamageType,
                      sessionDigest: run.sessionDigest)
    }

    func testScriptedTypedDamageReplayIsDeterministic() throws {
        var first = try scriptedRun()
        var second = try scriptedRun()
        var firstSamples: [Sample] = []
        var secondSamples: [Sample] = []
        for i in 0..<124 {
            firstSamples.append(try step(&first, i))
            secondSamples.append(try step(&second, i))
        }
        XCTAssertEqual(firstSamples, secondSamples)
        XCTAssertEqual(firstSamples[62].lastDamageType, .explosive)
        XCTAssertEqual(first.health, 80, "four 5-hit-point hits and no other damage")
        XCTAssertEqual(first.lastDamageType, .physical)
    }

    func testSaveRestoreMidSequencePreservesLastDamageTypeAndContinuesIdentically() throws {
        var control = try scriptedRun()
        var controlSamples: [Sample] = []
        for i in 0..<124 { controlSamples.append(try step(&control, i)) }

        var run = try scriptedRun()
        for i in 0..<40 { _ = try step(&run, i) }
        let codec = SaveCodec()
        var restored = try CaveRun.restore(from: try codec.decodeRun(try codec.encodeRun(run)))
        XCTAssertEqual(restored.lastDamageType, .acid)

        let atSave = controlSamples[39]
        XCTAssertEqual(restored.lastDamageCause, atSave.lastDamageCause)
        XCTAssertEqual(restored.health, atSave.health)
        XCTAssertEqual(restored.sessionDigest, atSave.sessionDigest)

        var restoredSamples: [Sample] = []
        for i in 40..<124 { restoredSamples.append(try step(&restored, i)) }
        XCTAssertEqual(restoredSamples, Array(controlSamples[40...]))
    }
}

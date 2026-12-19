import XCTest
@testable import SimulationCore

/// Every player `DamageCause` maps to a `DamageType`, and `CaveRun.lastDamageType`
/// follows the cause of the most recent applied hit. Observation only: no status
/// is triggered by these types yet.
final class PlayerDamageTypeTests: XCTestCase {

    // MARK: - Fixtures (copied: the originals are private to their test files)

    /// Fills the character's body cells with `material` (CaveRunTests hazard tests).
    private func paintUnderBody(_ material: Material, _ run: inout CaveRun) throws {
        let p = run.character.position
        for y in p.y..<(p.y + FixtureCharacter.height) {
            for x in p.x..<(p.x + FixtureCharacter.width) {
                try run.paint(material, at: CellPosition(x: x, y: y))
            }
        }
    }

    /// Floor whose top surface is y = -2 (standing y = -1), spanning x -30...30,
    /// with the character starting at `characterY` (PlayerHealthFallDamageTests).
    private func floorRun(
        characterY: Int, creatures: [Creature] = [], nextCreatureId: UInt64 = 1
    ) throws -> CaveRun {
        let seed: UInt64 = 42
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
            outcome: .playing, simulation: simulation, fallLimit: -1_000,
            creatures: creatures, nextCreatureId: nextCreatureId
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

    /// Gunpowder next to the spawn with fire beside it (CaveRunTests explosion test).
    private func explosionRun() throws -> (run: CaveRun, gunpowder: CellPosition) {
        var run = try CaveRun(seed: 1, width: 256, height: 128)
        let spawn = run.world.spawn
        let gunpowder = CellPosition(x: spawn.x + 5, y: spawn.y)
        try run.paint(.gunpowder, at: gunpowder)
        try run.paint(.fire, at: CellPosition(x: spawn.x + 6, y: spawn.y))
        return (run, gunpowder)
    }

    private let expectedTypes: [CaveRun.DamageCause: DamageType] = [
        .fire: .fire,
        .lava: .fire,
        .acid: .acid,
        .explosion: .explosive,
        .contact: .physical,
        .fallDamage: .physical,
        .fellBelowLimit: .physical,
        .fallingIce: .physical,
    ]

    // MARK: - Mapping

    func testEveryDamageCauseMapsToExpectedDamageType() {
        XCTAssertEqual(Set(CaveRun.DamageCause.allCases), Set(expectedTypes.keys))
        for cause in CaveRun.DamageCause.allCases {
            XCTAssertEqual(cause.damageType, expectedTypes[cause], "\(cause)")
        }
    }

    func testLastDamageTypeIsNilOnFreshRun() throws {
        let run = try CaveRun(seed: 42, width: 128, height: 64)
        XCTAssertNil(run.lastDamageCause)
        XCTAssertNil(run.lastDamageType)
    }

    // MARK: - Damage sink

    func testOneDamageUnitCostsHitPointsPerUnitForEveryCause() throws {
        let base = try CaveRun(seed: 42, width: 128, height: 64)
        for cause in CaveRun.DamageCause.allCases {
            var run = base
            run.damagePlayer(units: 1, cause: cause)
            XCTAssertEqual(run.health, run.maxHealth - CaveRun.playerHitPointsPerDamageUnit, "\(cause)")
            XCTAssertEqual(run.damageProtectionTimer, 30, "\(cause)")
            XCTAssertEqual(run.lastDamageCause, cause, "\(cause)")
            XCTAssertEqual(run.lastDamageType, expectedTypes[cause], "\(cause)")
            XCTAssertEqual(run.outcome, .playing, "\(cause)")
        }
    }

    func testLaterDifferentCauseHitOverwritesLastDamageType() throws {
        // The sink itself has no timer gate; the gate lives in advance.
        var run = try CaveRun(seed: 42, width: 128, height: 64)
        run.damagePlayer(hitPoints: 5, cause: .fire)
        XCTAssertEqual(run.lastDamageType, .fire)
        run.damagePlayer(hitPoints: 5, cause: .explosion)
        XCTAssertEqual(run.lastDamageType, .explosive)
        run.damagePlayer(hitPoints: 5, cause: .acid)
        XCTAssertEqual(run.lastDamageType, .acid)
    }

    func testLethalHitClampsAtZeroAndRecordsCauseAndType() throws {
        let base = try CaveRun(seed: 42, width: 128, height: 64)
        for cause in CaveRun.DamageCause.allCases {
            var run = base
            run.damagePlayer(hitPoints: 1_000, cause: cause)
            XCTAssertEqual(run.health, 0, "\(cause)")
            XCTAssertEqual(run.outcome, .died, "\(cause)")
            XCTAssertEqual(run.causeOfDeath, cause, "\(cause)")
            XCTAssertEqual(run.lastDamageType, expectedTypes[cause], "\(cause)")
        }
    }

    func testDamageDoesNotChangeSessionDigest() throws {
        let base = try CaveRun(seed: 42, width: 128, height: 64)
        var hit = base
        hit.damagePlayer(units: 1, cause: .fire)
        XCTAssertEqual(hit.sessionDigest, base.sessionDigest)
    }

    // MARK: - Real call sites through advance

    func testFellBelowLimitDeathReportsPhysical() throws {
        let seed: UInt64 = 42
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

    func testHazardMaterialsReportTypeThroughAdvance() throws {
        let cases: [(Material, CaveRun.DamageCause, DamageType)] = [
            (.fire, .fire, .fire),
            (.lava, .lava, .fire),
            (.acid, .acid, .acid),
        ]
        for (material, cause, type) in cases {
            var run = try CaveRun(seed: 42, width: 128, height: 64, modifiers: .pacifist)
            try paintUnderBody(material, &run)
            try run.advance(horizontal: 0, jump: false)
            XCTAssertEqual(run.health, run.maxHealth - CaveRun.playerHitPointsPerDamageUnit, "\(material)")
            XCTAssertEqual(run.lastDamageCause, cause, "\(material)")
            XCTAssertEqual(run.lastDamageType, type, "\(material)")
            XCTAssertEqual(run.damageProtectionTimer, 30, "\(material)")
        }
    }

    func testExplosionThroughAdvanceReportsExplosiveType() throws {
        let fixture = try explosionRun()
        var run = fixture.run
        let gunpowder = fixture.gunpowder
        try run.advance(horizontal: 0, jump: false)
        XCTAssertNotEqual(try run.simulation.snapshot.material(at: gunpowder), .gunpowder)
        XCTAssertEqual(run.health, 0)
        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.causeOfDeath, .explosion)
        XCTAssertEqual(run.lastDamageType, .explosive)
    }

    func testCreatureContactThroughAdvanceReportsPhysicalType() throws {
        let crawler = Creature(id: 1, kind: .crawler, position: CellPosition(x: 0, y: -1))
        var run = try floorRun(characterY: -1, creatures: [crawler], nextCreatureId: 2)
        let initialHealth = run.health
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.health, initialHealth - crawler.contactDamage * CaveRun.playerHitPointsPerDamageUnit)
        XCTAssertEqual(run.lastDamageCause, .contact)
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
            var run = try CaveRun(seed: 42, width: 128, height: 64, modifiers: .pacifist)
            XCTAssertTrue(run.selectPerk(.fireImmunity))
            try paintUnderBody(material, &run)
            try run.advance(horizontal: 0, jump: false)
            XCTAssertEqual(run.health, run.maxHealth, "\(material)")
            XCTAssertNil(run.lastDamageCause, "\(material)")
            XCTAssertNil(run.lastDamageType, "\(material)")
            XCTAssertEqual(run.damageProtectionTimer, 0, "\(material)")
            // Control: the sink still records an applied hit afterwards.
            run.damagePlayer(units: 1, cause: .explosion)
            XCTAssertEqual(run.lastDamageType, .explosive, "\(material)")
        }
    }

    func testExplosionImmunityLeavesLastDamageTypeNil() throws {
        // Explosions convert destructible cells to fire, so fire immunity isolates
        // the explosion gate; testExplosionThroughAdvanceReportsExplosiveType is the control.
        let fixture = try explosionRun()
        var run = fixture.run
        let gunpowder = fixture.gunpowder
        XCTAssertTrue(run.selectPerk(.explosionImmunity))
        XCTAssertTrue(run.selectPerk(.fireImmunity))
        try run.advance(horizontal: 0, jump: false)
        XCTAssertNotEqual(try run.simulation.snapshot.material(at: gunpowder), .gunpowder, "the blast happened")
        XCTAssertEqual(run.health, run.maxHealth)
        XCTAssertEqual(run.outcome, .playing)
        XCTAssertNil(run.lastDamageType)
        XCTAssertEqual(run.damageProtectionTimer, 0)
        run.damagePlayer(units: 1, cause: .contact)
        XCTAssertEqual(run.lastDamageType, .physical)
    }

    func testExplosionImmunityAloneBlocksExplosionCause() throws {
        // Without fire immunity the blast's fire cells may still hurt, so only the
        // explosion cause is asserted absent.
        let fixture = try explosionRun()
        var run = fixture.run
        let gunpowder = fixture.gunpowder
        XCTAssertTrue(run.selectPerk(.explosionImmunity))
        try run.advance(horizontal: 0, jump: false)
        XCTAssertNotEqual(try run.simulation.snapshot.material(at: gunpowder), .gunpowder, "the blast happened")
        XCTAssertNotEqual(run.lastDamageCause, .explosion)
        XCTAssertNotEqual(run.causeOfDeath, .explosion)
    }

    func testHitDuringProtectionWindowLeavesLastDamageTypeUnchanged() throws {
        var run = try CaveRun(seed: 42, width: 128, height: 64, modifiers: .pacifist)
        // The gate is in advance; direct sink calls ignore the timer.
        run.damagePlayer(hitPoints: 30, cause: .fire)
        try paintUnderBody(.acid, &run)
        try run.advance(horizontal: 0, jump: false)
        XCTAssertGreaterThan(run.damageProtectionTimer, 0)
        XCTAssertEqual(run.health, run.maxHealth - 30)
        XCTAssertEqual(run.lastDamageCause, .fire)
        XCTAssertEqual(run.lastDamageType, .fire)
    }

    // MARK: - Level instances

    func testLastDamageTypeIsScopedToOneLevelInstance() throws {
        // A new level (noSanctuary, or exitSanctuary) is a fresh CaveRun: health
        // carries over, the last damage does not. The sanctuary is a copy of the
        // level run and keeps it.
        var direct = try CaveRun(seed: 42, width: 128, height: 64, modifiers: [.pacifist, .noSanctuary])
        direct.damagePlayer(units: 1, cause: .fire)
        direct.levelComplete = true
        let next = try XCTUnwrap(direct.nextLevel(unlockedSpellIds: []))
        XCTAssertNil(next.lastDamageType)
        XCTAssertNil(next.lastDamageCause)
        XCTAssertEqual(next.health, direct.health)

        var run = try CaveRun(seed: 42, width: 128, height: 64, modifiers: .pacifist)
        run.damagePlayer(units: 1, cause: .fire)
        run.levelComplete = true
        var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        XCTAssertEqual(sanctuary.lastDamageType, .fire)
        let after = try XCTUnwrap(sanctuary.exitSanctuary())
        XCTAssertNil(after.lastDamageType)
    }

    // MARK: - Determinism and saves

    private struct Sample: Equatable {
        let health: Int
        let lastDamageCause: CaveRun.DamageCause?
        let lastDamageType: DamageType?
        let damageProtectionTimer: Int
        let sessionDigest: UInt64
    }

    private let schedule: [Int: CaveRun.DamageCause] = [0: .fire, 31: .acid, 62: .explosion, 93: .contact]

    private func scriptedRun() throws -> CaveRun {
        try CaveRun(seed: 42, width: 128, height: 64, modifiers: .pacifist)
    }

    private func step(_ run: inout CaveRun, _ i: Int) throws -> Sample {
        if let cause = schedule[i] {
            run.damagePlayer(hitPoints: 5, cause: cause)
        }
        try run.advance(horizontal: 0, jump: false)
        return Sample(health: run.health, lastDamageCause: run.lastDamageCause,
                      lastDamageType: run.lastDamageType,
                      damageProtectionTimer: run.damageProtectionTimer,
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
        XCTAssertGreaterThan(restored.damageProtectionTimer, 0)
        XCTAssertEqual(restored.damageProtectionTimer, atSave.damageProtectionTimer)
        XCTAssertEqual(restored.sessionDigest, atSave.sessionDigest)

        var restoredSamples: [Sample] = []
        for i in 40..<124 { restoredSamples.append(try step(&restored, i)) }
        XCTAssertEqual(restoredSamples, Array(controlSamples[40...]))
    }
}

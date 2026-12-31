/// Tests for creature damage types, resistances, armor, and status effects.
/// Covers the full resistance matrix, status interactions, armor absorption,
/// deterministic replay via sessionDigest, and digest encoding.
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class CreatureDefensesTests: XCTestCase {

    // MARK: - Helpers

    /// Finds a position with solid ground (material below is solid) in the generated world.
    /// Verifies the creature's body would fit above the ground without overlapping solid cells.
    private func findSolidGround(in world: CaveWorld, near position: CellPosition, radius: Int = 80) -> CellPosition? {
        for dy in -radius...radius {
            for dx in -radius...radius {
                let testPos = CellPosition(x: position.x + dx, y: position.y + dy)
                // Check multiple cells below for solid ground (y decreases downward in this coord system)
                for footOffset in 1...6 {
                    let below = CellPosition(x: testPos.x, y: testPos.y - footOffset)
                    // Creatures are anchored at their lower-left cell and up to 5 wide:
                    // the whole footprint, plus room to walk for a few ticks, needs a
                    // floor and an empty body.
                    let floor = (-4..<9).allSatisfy {
                        world.material(at: CellPosition(x: below.x + $0, y: below.y)).blocksCharacter
                    }
                    if floor {
                        let bodyBottom = below.y + 1
                        let fits = (-4..<9).allSatisfy { dx in
                            (0..<6).allSatisfy { dy2 in
                                world.material(at: CellPosition(x: testPos.x + dx, y: bodyBottom + dy2)) == .empty
                            }
                        }
                        if fits {
                            return CellPosition(x: testPos.x, y: bodyBottom)
                        }
                    }
                }
            }
        }
        return nil
    }

    private func makeRun(creatures: [Creature] = [],
                         character: FixtureCharacter? = nil,
                         seed: UInt64 = DailyWorld.seed) throws -> (run: CaveRun, ground: CellPosition) {
        let base = try CaveRun(seed: seed, width: 256, height: 128)
        let distant = character ?? FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                                          y: base.world.spawn.y - 200))
        let ground = findSolidGround(in: base.world, near: base.world.spawn) ?? base.world.spawn
        return (
            run: CaveRun(
                seed: base.seed,
                size: base.size,
                world: base.world,
                character: distant,
                outcome: .playing,
                simulation: base.simulation,
                fallLimit: base.fallLimit,
                creatures: creatures,
                nextCreatureId: UInt64(creatures.count + 1)
            ),
            ground: ground
        )
    }

    private func species(_ id: String) -> CreatureSpecies {
        speciesCatalog.first { $0.id == id }!
    }

    // MARK: - Resistance matrix

    func testResistanceMatrix_7Types_x_4Profiles() throws {
        // DamageType.allCases order: physical, fire, acid, electric, frost, explosive, poison
        // Profiles: fleshy (crawler), armored (basher), mechanical (crystalstalker), elemental (emberwing)
        struct Expectation {
            let profile: String
            let multipliers: [DamageType: Double]
            let baseArmor: Int
        }

        let expectations: [Expectation] = [
            Expectation(profile: "fleshy",
                        multipliers: [:], // all 1.0
                        baseArmor: 0),
            Expectation(profile: "armored",
                        multipliers: [.physical: 0.5, .explosive: 0.5],
                        baseArmor: 4),
            Expectation(profile: "mechanical",
                        multipliers: [.poison: 0.0, .electric: 2.0, .physical: 0.75],
                        baseArmor: 2),
            Expectation(profile: "elemental",
                        multipliers: [.fire: 0.0, .frost: 2.0],
                        baseArmor: 0),
        ]

        for exp in expectations {
            let profile = DefenseProfiles.profile(for: exp.profile)
            let armor = DefenseProfiles.armor(for: exp.profile)
            XCTAssertEqual(armor, exp.baseArmor, "\(exp.profile) baseArmor")

            for type in DamageType.allCases {
                let expected = exp.multipliers[type] ?? 1.0
                let actual = profile.multiplier(for: type)
                XCTAssertEqual(actual, expected,
                               "\(exp.profile) vs \(type): expected \(expected), got \(actual)")
            }
        }
    }

    // MARK: - Species-specific resistance

    func testEmberwingFireImmuneLavaContact() throws {
        // Emberwing (elemental) is fire-immune and should survive lava indefinitely.
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let ground = findSolidGround(in: base.world, near: base.world.spawn) ?? base.world.spawn
        let emberwing = Creature(id: 1, kind: .emberwing, position: ground)
        var run = CaveRun(
            seed: base.seed,
            size: base.size,
            world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                                            y: base.world.spawn.y - 200)),
            outcome: .playing,
            simulation: base.simulation,
            fallLimit: base.fallLimit,
            creatures: [emberwing],
            nextCreatureId: UInt64(emberwing.id + 1)
        )

        // Place lava under the emberwing's body cells.
        for cell in emberwing.bodyCells {
            try run.testEnqueueMaterial(.lava, at: CellPosition(x: cell.x, y: cell.y + 1))
        }
        try run.testAdvanceSimulation()

        // Stand in lava for many ticks; health and armor should remain unchanged.
        let initialHealth = run.creatures[0].health
        let initialArmor = run.creatures[0].armor
        for _ in 0..<100 {
            try run.advance(horizontal: 0, jump: false)
        }
        XCTAssertEqual(run.creatures[0].health, initialHealth, "Fire-immune species should not lose health in lava")
        XCTAssertEqual(run.creatures[0].armor, initialArmor, "Armor should not be affected by non-physical damage")
        XCTAssertNil(run.creatures[0].statuses[.burning], "Fire-immune species should never receive burning status")
    }

    func testCrystalstalkerMechanicalProfile() throws {
        // Mechanical: poison 0.0 (immune), electric 2.0, physical 0.75
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let ground = findSolidGround(in: base.world, near: base.world.spawn) ?? base.world.spawn
        let crystalstalker = Creature(id: 1, kind: .crystalstalker, position: ground)
        var run = CaveRun(
            seed: base.seed,
            size: base.size,
            world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                                            y: base.world.spawn.y - 200)),
            outcome: .playing,
            simulation: base.simulation,
            fallLimit: base.fallLimit,
            creatures: [crystalstalker],
            nextCreatureId: UInt64(crystalstalker.id + 1)
        )


        // Poison damage → 0 health lost
        run.testInjectDamage(projectilePaths: [(projectileId: 1, cells: [ground], damageType: .poison, damageBonus: 0, owner: .player)], explosions: [])
        run.advanceCreatures()
        XCTAssertEqual(run.creatures[0].health, crystalstalker.maxHealth, "Mechanical should be immune to poison")

        // Electric damage → 2× (projectileDamage=1 → scaled=2, no armor for electric)
        let initialHealth = run.creatures[0].health
        run.testInjectDamage(projectilePaths: [(projectileId: 1, cells: [ground], damageType: .electric, damageBonus: 0, owner: .player)], explosions: [])
        run.advanceCreatures()
        XCTAssertEqual(run.creatures[0].health, initialHealth - 2, "Mechanical should take 2× electric damage")

        // Physical damage → 0.75× rounded (projectileDamage=1 → scaled=1, armor=2 absorbs 1, health damage=0)
        let initialHealth2 = run.creatures[0].health
        run.testInjectDamage(projectilePaths: [(projectileId: 1, cells: [ground], damageType: .physical, damageBonus: 0, owner: .player)], explosions: [])
        run.advanceCreatures()
        XCTAssertEqual(run.creatures[0].health, initialHealth2, "Physical damage 0.75× rounded to 1, absorbed by armor=2")
        XCTAssertEqual(run.creatures[0].armor, 1, "Armor should be reduced by 1")
    }

    func testBasherArmorAbsorbsPhysical() throws {
        // Armored: physical 0.5, explosive 0.5; base armor 4
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let ground = findSolidGround(in: base.world, near: base.world.spawn) ?? base.world.spawn
        let basher = Creature(id: 1, kind: .basher, position: ground)
        var run = CaveRun(
            seed: base.seed,
            size: base.size,
            world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                                            y: base.world.spawn.y - 200)),
            outcome: .playing,
            simulation: base.simulation,
            fallLimit: base.fallLimit,
            creatures: [basher],
            nextCreatureId: UInt64(basher.id + 1)
        )


        // First hit: projectileDamage=2, physical 0.5 → scaled=1, armor=4 absorbs 1, health damage=0
        let target = ground
        run.testInjectDamage(projectilePaths: [(projectileId: 1, cells: [target], damageType: .physical, damageBonus: 0, owner: .player)], explosions: [])
        run.advanceCreatures()
        XCTAssertEqual(run.creatures[0].health, basher.maxHealth)
        XCTAssertEqual(run.creatures[0].armor, 3, "Armor reduced to 3")

        // Four hits total to deplete armor (3 more)
        for _ in 0..<3 {
            run.testInjectDamage(projectilePaths: [(projectileId: 1, cells: [target], damageType: .physical, damageBonus: 0, owner: .player)], explosions: [])
            run.advanceCreatures()
        }
        XCTAssertEqual(run.creatures[0].armor, 0, "Armor depleted after 4 hits")
        XCTAssertEqual(run.creatures[0].health, basher.maxHealth, "Health unchanged while armor absorbed")

        // Fifth hit: armor=0, physical 0.5×2=1 → health damage=1
        run.testInjectDamage(projectilePaths: [(projectileId: 1, cells: [target], damageType: .physical, damageBonus: 0, owner: .player)], explosions: [])
        run.advanceCreatures()
        XCTAssertEqual(run.creatures[0].health, basher.maxHealth - 1, "Health damaged after armor depleted")
        XCTAssertEqual(run.creatures[0].armor, 0, "Armor stays at 0")
    }

    // MARK: - Status interactions

    func testWetElectricStuns() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let ground = findSolidGround(in: base.world, near: base.world.spawn) ?? base.world.spawn
        let crawler = Creature(id: 1, kind: .crawler, position: ground)
        var run = CaveRun(
            seed: base.seed,
            size: base.size,
            world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                                            y: base.world.spawn.y - 200)),
            outcome: .playing,
            simulation: base.simulation,
            fallLimit: base.fallLimit,
            creatures: [crawler],
            nextCreatureId: UInt64(crawler.id + 1)
        )


        // Apply wet status (simulate water contact)
        run.testApplyStatusToCreature(at: 0, StatusEffect(status: .wet, remainingTicks: 120, source: .materialWater, potency: 0))

        // Apply electric damage → should stun, remove wet
        run.testInjectDamage(projectilePaths: [(projectileId: 1, cells: [ground], damageType: .electric, damageBonus: 0, owner: .player)], explosions: [])
        run.advanceCreatures()

        XCTAssertNil(run.creatures[0].statuses[.wet], "Wet should be removed by electric")
        XCTAssertNotNil(run.creatures[0].statuses[.stunned], "Should be stunned")
        XCTAssertEqual(run.creatures[0].statuses[.stunned]!.remainingTicks, 60, "Stun duration 60 ticks")
    }

    func testWaterClearsBurning() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let ground = findSolidGround(in: base.world, near: base.world.spawn) ?? base.world.spawn
        let crawler = Creature(id: 1, kind: .crawler, position: ground)
        var run = CaveRun(
            seed: base.seed,
            size: base.size,
            world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                                            y: base.world.spawn.y - 200)),
            outcome: .playing,
            simulation: base.simulation,
            fallLimit: base.fallLimit,
            creatures: [crawler],
            nextCreatureId: UInt64(crawler.id + 1)
        )


        // Apply burning status
        run.testApplyStatusToCreature(at: 0, StatusEffect(status: .burning, remainingTicks: 120, source: .materialFire, potency: 1))

        // Place water under crawler and advance → water clears burning, adds wet
        for cell in crawler.bodyCells {
            try run.testEnqueueMaterial(.water, at: CellPosition(x: cell.x, y: cell.y + 1))
        }
        try run.testAdvanceSimulation()
        try run.advance(horizontal: 0, jump: false) // triggers body scan + status tick

        XCTAssertNil(run.creatures[0].statuses[.burning], "Water should clear burning")
        XCTAssertNotNil(run.creatures[0].statuses[.wet], "Water should apply wet")
        XCTAssertEqual(run.creatures[0].statuses[.wet]!.remainingTicks, 120, "Wet duration 120 ticks")
    }

    func testFrostOnWetFreezes() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let ground = findSolidGround(in: base.world, near: base.world.spawn) ?? base.world.spawn
        let crawler = Creature(id: 1, kind: .crawler, position: ground)
        var run = CaveRun(
            seed: base.seed,
            size: base.size,
            world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                                            y: base.world.spawn.y - 200)),
            outcome: .playing,
            simulation: base.simulation,
            fallLimit: base.fallLimit,
            creatures: [crawler],
            nextCreatureId: UInt64(crawler.id + 1)
        )


        // Apply wet status
        run.testApplyStatusToCreature(at: 0, StatusEffect(status: .wet, remainingTicks: 120, source: .materialWater, potency: 0))

        // Apply frost damage → should freeze, remove wet
        run.testInjectDamage(projectilePaths: [(projectileId: 1, cells: [ground], damageType: .frost, damageBonus: 0, owner: .player)], explosions: [])
        run.advanceCreatures()

        XCTAssertNil(run.creatures[0].statuses[.wet], "Wet should be removed by frost")
        XCTAssertNotNil(run.creatures[0].statuses[.frozen], "Should be frozen")
        XCTAssertEqual(run.creatures[0].statuses[.frozen]!.remainingTicks, 180, "Freeze duration 180 ticks")
    }

    func testFireThawsFrozen() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let ground = findSolidGround(in: base.world, near: base.world.spawn) ?? base.world.spawn
        let crawler = Creature(id: 1, kind: .crawler, position: ground)
        var run = CaveRun(
            seed: base.seed,
            size: base.size,
            world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                                            y: base.world.spawn.y - 200)),
            outcome: .playing,
            simulation: base.simulation,
            fallLimit: base.fallLimit,
            creatures: [crawler],
            nextCreatureId: UInt64(crawler.id + 1)
        )


        // Apply frozen status
        run.testApplyStatusToCreature(at: 0, StatusEffect(status: .frozen, remainingTicks: 180, source: .materialIce, potency: 0))

        // Apply fire damage → should thaw, apply burning
        run.testInjectDamage(projectilePaths: [(projectileId: 1, cells: [ground], damageType: .fire, damageBonus: 0, owner: .player)], explosions: [])
        run.advanceCreatures()

        XCTAssertNil(run.creatures[0].statuses[.frozen], "Frozen should be removed by fire")
        XCTAssertNotNil(run.creatures[0].statuses[.burning], "Should be burning after thaw")
        XCTAssertEqual(run.creatures[0].statuses[.burning]!.remainingTicks, 120, "Burning duration 120 ticks")
    }

    func testFrozenBlocksMovementAndAttack() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let ground = findSolidGround(in: base.world, near: base.world.spawn) ?? base.world.spawn
        let crawler = Creature(id: 1, kind: .crawler, position: ground)
        var run = CaveRun(
            seed: base.seed,
            size: base.size,
            world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                                            y: base.world.spawn.y - 200)),
            outcome: .playing,
            simulation: base.simulation,
            fallLimit: base.fallLimit,
            creatures: [crawler],
            nextCreatureId: UInt64(crawler.id + 1)
        )


        // Apply frozen status
        run.testApplyStatusToCreature(at: 0, StatusEffect(status: .frozen, remainingTicks: 60, source: .materialIce, potency: 0))
        let initialPos = run.creatures[0].position

        // Advance many ticks — frozen creature should not move
        for _ in 0..<20 {
            try run.advance(horizontal: 0, jump: false)
        }
        XCTAssertEqual(run.creatures[0].position, initialPos, "Frozen creature should not move")
    }

    // MARK: - Deterministic replay

    func testDeterministicReplayGoldenDigest() throws {
        // Two runs with same seed and same scripted inputs → identical sessionDigest at every tick.
        let digests1 = try distantCharacterSessionDigests(seed: 12345)
        let digests2 = try distantCharacterSessionDigests(seed: 12345)

        for (i, (d1, d2)) in zip(digests1, digests2).enumerated() {
            XCTAssertEqual(d1, d2, "Tick \(i): sessionDigest mismatch")
        }

        // Golden value for seed 12345 at tick 50 (computed once and frozen)
        // Updated after fixing budgetDepthScaling for levels 1-2 (was 0xd4a009a701031dca)
        // Updated after fixing powder diagonal sliding (was 0xfa52a8490c41005a)
        // Updated after DiggingSpells test fix
        // Updated after liquid horizontal bias fix (was 0x4b075eb3af4d0116)
        // Updated after steamDragPhase persistence fix (was 0xa6e4d6e3c3d7b9da)
        // Updated after final liquid bias fix verification (was 0xa6f0276b2c7e405a)
        // Updated after liquid diagonal & displacement bias fix (was 0xa6b775f5c7b41842)
        // Updated after powder-prefer-down fix (powder movement priority: down first)
        // Updated after the cavern-first layout, digest version 19 (was 0x631b925b47256d4b)
        // Updated after material motion state, digest version 20 (was 0xfcf2f310863b8723)
        // Updated after the spawn landing floor and lava wall fix (was 0x2e197167ec5bd37c)
        // Updated after player health and creature bite pause joined the session digest (was 0x0701b53c10ec0728)
        // Updated after the phased pass became the only schedule; equals the last row of the
        // one-worker trace testPhasedReplayGoldenDigest pins (was 0xcc3b522d23dbfc2e)
        // Updated after biome structure rooms joined roster worlds, digest version 22 (was 0x1525737ea00921a4)
        // Updated after the debris state joined the session digest, digest version 23 (was 0x4672be5c403cffa5)
        // Updated after the wider biome creature rosters, no version change (was 0x3264fbf6f5e5c249)
        // Updated after caves gained room for a 7 x 16 body, rulesVersion 38 (was 0xa3425633f58d0bb8)
        // Updated after the cell thermal fields and turn counters replaced the heat, digest version 24 (was 0x5fd0f22b2b53729b)
        let expectedGolden: UInt64 = 0x26207239be62398a
        XCTAssertEqual(digests1.last, expectedGolden, "Golden digest changed")
        assertDefaultTraceMatchesPhasedTable(key: "CreatureDefensesTests/testPhasedReplayGoldenDigest",
                                             trace: digests1.map { [$0] })
    }

    /// The session digest before each of 50 advances of a Cave Run whose character stands far from the creatures.
    private func distantCharacterSessionDigests(seed: UInt64, schedule: SimulationSchedule = .singleWorker) throws -> [UInt64] {
        var run = try CaveRun(seed: seed, width: 256, height: 128, schedule: schedule)
        let distant = FixtureCharacter(position: CellPosition(x: run.world.spawn.x + 200,
                                                              y: run.world.spawn.y - 200))
        run.character = distant
        var digests: [UInt64] = []
        for _ in 0..<50 {
            digests.append(run.sessionDigest)
            try run.advance(horizontal: 1, jump: false)
        }
        return digests
    }

    /// The distant-character script under `.phased(workers:)`: seed 12345, identical on workers 1, 2 and 4.
    func testPhasedReplayGoldenDigest() throws {
        try assertPhasedReplayAgrees(key: "CreatureDefensesTests/testPhasedReplayGoldenDigest") { schedule in
            try distantCharacterSessionDigests(seed: 12345, schedule: schedule).map { [$0] }
        }
    }

    func testSessionDigestEncodingDocumented() throws {
        // Verify the sessionDigest encoding matches the documented layout by
        // recomputing manually for a known state.
        let crawler = Creature(id: 42, kind: .crawler, position: CellPosition(x: 10, y: 20))
        let run = try makeRun(creatures: [crawler]).run

        // Compute expected digest manually using the same FNV-1a steps
        var expected: UInt64 = 0
        func fnv1a(_ hash: UInt64, _ word: UInt64) -> UInt64 {
            var h = hash ^ word
            h &*= 0x100000001b3
            return h
        }
        expected = fnv1a(expected, run.simulation.snapshot.digest)
        expected = fnv1a(expected, 100_000) // player health in thousandths
        expected = fnv1a(expected, 1) // creature count
        // creature: id=42, kind=crawler(0), state=idle(0), pos=(10,20), dir=right(1), health=3, armor=0,
        // damageCooldown=0, stateTicks=0, phase=0, movementPhase=0, bitePauseRemaining=0, statuses=0
        expected = fnv1a(expected, 42)
        expected = fnv1a(expected, 0) // kind index (crawler is first in allCases)
        expected = fnv1a(expected, 0) // state index (idle is first in allCases)
        expected = fnv1a(expected, UInt64(bitPattern: Int64(10))) // x (signed bit pattern)
        expected = fnv1a(expected, UInt64(bitPattern: Int64(20))) // y (signed bit pattern)
        expected = fnv1a(expected, UInt64(bitPattern: Int64(1))) // direction (right = 1, signed)
        expected = fnv1a(expected, UInt64(bitPattern: Int64(3))) // health (signed)
        expected = fnv1a(expected, UInt64(bitPattern: Int64(0))) // armor (signed)
        expected = fnv1a(expected, UInt64(bitPattern: Int64(0))) // damageCooldown
        expected = fnv1a(expected, UInt64(bitPattern: Int64(0))) // stateTicks
        expected = fnv1a(expected, UInt64(bitPattern: Int64(0))) // phase
        expected = fnv1a(expected, UInt64(bitPattern: Int64(0))) // movementPhase
        expected = fnv1a(expected, UInt64(bitPattern: Int64(0))) // bitePauseRemaining
        expected = fnv1a(expected, 0) // status count
        expected = fnv1a(expected, 0) // debris count
        expected = fnv1a(expected, 1) // next debris id

        XCTAssertEqual(run.sessionDigest, expected, "Manual digest must match code")
    }

    // MARK: - Armor edge cases

    func testArmorOnlyAbsorbsPhysical() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let ground = findSolidGround(in: base.world, near: base.world.spawn) ?? base.world.spawn
        let basher = Creature(id: 1, kind: .basher, position: ground)
        var run = CaveRun(
            seed: base.seed,
            size: base.size,
            world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                                            y: base.world.spawn.y - 200)),
            outcome: .playing,
            simulation: base.simulation,
            fallLimit: base.fallLimit,
            creatures: [basher],
            nextCreatureId: UInt64(basher.id + 1)
        )


        // Direct unit test of applyDamage to verify explosive damage calculation
        var directCreature = Creature(id: 999, kind: .basher, position: ground)
        _ = directCreature.applyDamage(2, type: .explosive, source: .projectile, statusSource: .projectile)
        XCTAssertEqual(directCreature.health, basher.maxHealth - 1, "Direct explosive damage = 1")
        XCTAssertEqual(directCreature.armor, 4, "Armor not absorbed for explosive")

        // Fire damage (type .fire) should NOT be absorbed by armor, even if armored profile has physical 0.5
        // armored profile: fire multiplier = 1.0 (not in dict). projectileDamage=2 → scaled=2.
        run.testInjectDamage(projectilePaths: [(projectileId: 1, cells: [ground], damageType: .fire, damageBonus: 0, owner: .player)], explosions: [])
        run.advanceCreatures()
        XCTAssertEqual(run.creatures[0].armor, 4, "Armor should not absorb fire damage")
        // Fire does 2 damage → health damaged
        XCTAssertEqual(run.creatures[0].health, basher.maxHealth - 2, "Fire damage goes through armor")

        // Clear burning status to avoid periodic damage in next tick
        run.testMutateCreature(at: 0) { $0.statuses = StatusSlots() }

        // Explosive damage: armored has 0.5 multiplier, but armor doesn't absorb explosive
        // projectileDamage=2 × 0.5 = 1
        run.testInjectDamage(projectilePaths: [(projectileId: 1, cells: [ground], damageType: .explosive, damageBonus: 0, owner: .player)], explosions: [])
        run.advanceCreatures()
        XCTAssertEqual(run.creatures[0].armor, 4, "Armor should not absorb explosive damage")
        XCTAssertEqual(run.creatures[0].health, basher.maxHealth - 3, "Explosive damage goes through armor")
    }

    func testImmunityShortCircuitsBeforeArmor() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let ground = findSolidGround(in: base.world, near: base.world.spawn) ?? base.world.spawn
        let crystalstalker = Creature(id: 1, kind: .crystalstalker, position: ground)
        var run = CaveRun(
            seed: base.seed,
            size: base.size,
            world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                                            y: base.world.spawn.y - 200)),
            outcome: .playing,
            simulation: base.simulation,
            fallLimit: base.fallLimit,
            creatures: [crystalstalker],
            nextCreatureId: UInt64(crystalstalker.id + 1)
        )


        // Poison: mechanical is immune (multiplier 0.0) — armor should not be involved
        run.testInjectDamage(projectilePaths: [(projectileId: 1, cells: [ground], damageType: .poison, damageBonus: 0, owner: .player)], explosions: [])
        run.advanceCreatures()
        XCTAssertEqual(run.creatures[0].health, crystalstalker.maxHealth, "Immune → no health damage")
        XCTAssertEqual(run.creatures[0].armor, 2, "Armor unchanged when immune")
    }

    // MARK: - Status refresh rule

    func testStatusRefreshNeverStacks() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let ground = findSolidGround(in: base.world, near: base.world.spawn) ?? base.world.spawn
        let crawler = Creature(id: 1, kind: .crawler, position: ground)
        var run = CaveRun(
            seed: base.seed,
            size: base.size,
            world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                                            y: base.world.spawn.y - 200)),
            outcome: .playing,
            simulation: base.simulation,
            fallLimit: base.fallLimit,
            creatures: [crawler],
            nextCreatureId: UInt64(crawler.id + 1)
        )


        // Apply burning twice with different durations/potencies
        run.testApplyStatusToCreature(at: 0, StatusEffect(status: .burning, remainingTicks: 100, source: .materialFire, potency: 1))
        run.testApplyStatusToCreature(at: 0, StatusEffect(status: .burning, remainingTicks: 200, source: .projectile, potency: 2))

        // Should refresh to max of both: remainingTicks=200, potency=2
        XCTAssertEqual(run.creatures[0].statuses[.burning]!.remainingTicks, 200)
        XCTAssertEqual(run.creatures[0].statuses[.burning]!.potency, 2)
        XCTAssertEqual(run.creatures[0].statuses.count, 1, "Only one slot per status")

        // Reapply with lower values — should not reduce
        run.testApplyStatusToCreature(at: 0, StatusEffect(status: .burning, remainingTicks: 50, source: .explosion, potency: 1))
        XCTAssertEqual(run.creatures[0].statuses[.burning]!.remainingTicks, 200)
        XCTAssertEqual(run.creatures[0].statuses[.burning]!.potency, 2)
    }

    // MARK: - Frozen blocks contact damage (review: frozen should not attack)

    func testFrozenBlocksContactDamage() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let ground = findSolidGround(in: base.world, near: base.world.spawn) ?? base.world.spawn
        let crawler = Creature(id: 1, kind: .crawler, position: ground)
        var run = CaveRun(
            seed: base.seed,
            size: base.size,
            world: base.world,
            character: FixtureCharacter(position: ground),
            outcome: .playing,
            simulation: base.simulation,
            fallLimit: base.fallLimit,
            creatures: [crawler],
            nextCreatureId: UInt64(crawler.id + 1)
        )

        // Apply frozen status
        run.testApplyStatusToCreature(at: 0, StatusEffect(status: .frozen, remainingTicks: 60, source: .materialIce, potency: 0))

        // Character overlaps creature body (contact)
        let initialHealth = run.health

        // Advance one tick — frozen should block attack, no contact damage
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.health, initialHealth, "Frozen creature should not deal contact damage")

        // Clear frozen directly to isolate the contact-damage path (thawing via
        // fire would also add burning, whose periodic damage would confound the
        // assertion).
        run.testMutateCreature(at: 0) { $0.statuses.remove(.frozen) }

        // Advance again — thawed creature should deal contact damage
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.health, initialHealth - 6, "Thawed creature should deal contact damage")
    }

    // MARK: - Burning/Poison expiry without self-refresh (review: periodic damage must not re-apply status)

    func testBurningAndPoisonExpire() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let ground = findSolidGround(in: base.world, near: base.world.spawn) ?? base.world.spawn
        let crawler = Creature(id: 1, kind: .crawler, position: ground)
        // Character on solid ground, far enough from the creature to avoid contact,
        // but not below the fall limit (which would kill the character on tick 1
        // and stop creature advancement via outcome == .died).
        let charPos = CellPosition(x: ground.x + 100, y: ground.y)
        var run = CaveRun(
            seed: base.seed,
            size: base.size,
            world: base.world,
            character: FixtureCharacter(position: charPos),
            outcome: .playing,
            simulation: base.simulation,
            fallLimit: base.fallLimit,
            creatures: [crawler],
            nextCreatureId: UInt64(crawler.id + 1)
        )

        // Apply burning with short duration (5 ticks). Crawler has 3 health,
        // burning potency 1 -> 1 damage/tick -> dies on tick 3. Status stops
        // ticking after death.
        run.testApplyStatusToCreature(at: 0, StatusEffect(status: .burning, remainingTicks: 5, source: .materialFire, potency: 1))
        let initialHealth = run.creatures[0].health

        // Tick 1: remaining 5->4, health 3->2
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.creatures[0].statuses[.burning]!.remainingTicks, 4, "After 1 tick: 5->4")
        XCTAssertEqual(run.creatures[0].health, initialHealth - 1, "After 1 tick: 1 damage")

        // Tick 2: remaining 4->3, health 2->1
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.creatures[0].statuses[.burning]!.remainingTicks, 3, "After 2 ticks: 4->3")
        XCTAssertEqual(run.creatures[0].health, initialHealth - 2, "After 2 ticks: 2 damage")

        // Tick 3: remaining 3->2, health 1->0 (dead). Creature dies; no more status ticks.
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.creatures[0].statuses[.burning]!.remainingTicks, 2, "After 3 ticks: 3->2 (creature dies)")
        XCTAssertFalse(run.creatures[0].alive, "Creature should be dead after 3 damage")

        // Tick 4: creature dead, status frozen at remainingTicks=2
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.creatures[0].statuses[.burning]!.remainingTicks, 2, "After 4 ticks: status frozen after death")
        XCTAssertFalse(run.creatures[0].alive, "Still dead")

        // Tick 5: same
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.creatures[0].statuses[.burning]!.remainingTicks, 2, "After 5 ticks: status frozen after death")
        XCTAssertFalse(run.creatures[0].alive, "Still dead")

        // Same for poison on basher (6 health, armored - no poison resistance).
        // Poison potency 1 -> 1 damage/tick -> survives 5 ticks with 1 health left.
        // Status expires on tick 5 (remaining 1->0).
        // Use a fresh CaveRun to avoid sharing simulation state with the first run.
        let base2 = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let ground2 = findSolidGround(in: base2.world, near: base2.world.spawn) ?? base2.world.spawn
        let basher = Creature(id: 1, kind: .basher, position: ground2)
        var run2 = CaveRun(
            seed: base2.seed,
            size: base2.size,
            world: base2.world,
            character: FixtureCharacter(position: CellPosition(x: ground2.x + 100, y: ground2.y)),
            outcome: .playing,
            simulation: base2.simulation,
            fallLimit: base2.fallLimit,
            creatures: [basher],
            nextCreatureId: 2
        )
        run2.testApplyStatusToCreature(at: 0, StatusEffect(status: .poisoned, remainingTicks: 5, source: .materialAcid, potency: 1))
        let initialHealth2 = run2.creatures[0].health

        // Ticks 1-4: remaining 5->4->3->2->1, health 6->5->4->3->2
        for tick in 1...4 {
            try run2.advance(horizontal: 0, jump: false)
            XCTAssertEqual(run2.creatures[0].statuses[.poisoned]!.remainingTicks, 5 - tick, "Poison tick \(tick): remaining=\(5-tick)")
            XCTAssertEqual(run2.creatures[0].health, initialHealth2 - tick, "Health after tick \(tick)")
        }

        // Tick 5: remaining 1->0 (expired), health 2->1
        try run2.advance(horizontal: 0, jump: false)
        XCTAssertNil(run2.creatures[0].statuses[.poisoned], "Poison expired on tick 5")
        XCTAssertTrue(run2.creatures[0].alive, "Basher survives with 1 health")
        XCTAssertEqual(run2.creatures[0].health, initialHealth2 - 5, "Exactly 5 poison damage dealt")
    }

    // MARK: - Mixed-type projectile hits (review: projectile type overwrite bug)

    func testMixedTypeProjectileHits() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let ground = findSolidGround(in: base.world, near: base.world.spawn) ?? base.world.spawn
        let crawler = Creature(id: 1, kind: .crawler, position: ground)
        var run = CaveRun(
            seed: base.seed,
            size: base.size,
            world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200, y: base.world.spawn.y - 200)),
            outcome: .playing,
            simulation: base.simulation,
            fallLimit: base.fallLimit,
            creatures: [crawler],
            nextCreatureId: UInt64(crawler.id + 1)
        )

        // Inject two projectiles of different types hitting the same creature in one tick:
        // 1. Poison (which mechanical is immune to) - this should do 0 damage
        // 2. Physical (which mechanical takes 0.75x, armor absorbs 1) - this should do damage
        // If bug exists: second hit's type overwrites first, poison immunity would apply to both
        run.testInjectDamage(
            projectilePaths: [
                (projectileId: 1, cells: [ground], damageType: .poison, damageBonus: 0, owner: .player),
                (projectileId: 2, cells: [ground], damageType: .physical, damageBonus: 0, owner: .player)
            ],
            explosions: []
        )
        run.advanceCreatures()

        // Crawler (fleshy) takes full physical damage, poison does 1
        // projectileDamage=1, fleshy: poison=1, physical=1 → total health damage = 2
        XCTAssertEqual(run.creatures[0].health, crawler.maxHealth - 2, "Both projectile types should apply independently")

        // Test mechanical: poison immune (0), physical 0.75→1 absorbed by armor=2 → 0 health damage
        let crystalstalker = Creature(id: 2, kind: .crystalstalker, position: ground)
        var run2 = CaveRun(
            seed: base.seed,
            size: base.size,
            world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200, y: base.world.spawn.y - 200)),
            outcome: .playing,
            simulation: base.simulation,
            fallLimit: base.fallLimit,
            creatures: [crystalstalker],
            nextCreatureId: UInt64(crystalstalker.id + 1)
        )
        run2.testInjectDamage(
            projectilePaths: [
                (projectileId: 1, cells: [ground], damageType: .poison, damageBonus: 0, owner: .player),
                (projectileId: 2, cells: [ground], damageType: .physical, damageBonus: 0, owner: .player)
            ],
            explosions: []
        )
        run2.advanceCreatures()
        // Poison: immune → 0. Physical: 0.75*1=1, armor=2 absorbs 1 → 0 health damage
        XCTAssertEqual(run2.creatures[0].health, crystalstalker.maxHealth, "Mechanical: poison immune, physical absorbed by armor")
        XCTAssertEqual(run2.creatures[0].armor, 1, "Armor reduced by 1 from physical hit")
    }

    // MARK: - Emberwing positive control (review: verify lava actually contacts)

    func testEmberwingLavaPositiveControl() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let ground = findSolidGround(in: base.world, near: base.world.spawn) ?? base.world.spawn
        let crawler = Creature(id: 1, kind: .crawler, position: ground)
        var run = CaveRun(
            seed: base.seed,
            size: base.size,
            world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200, y: base.world.spawn.y - 200)),
            outcome: .playing,
            simulation: base.simulation,
            fallLimit: base.fallLimit,
            creatures: [crawler],
            nextCreatureId: UInt64(crawler.id + 1)
        )

        // Place lava under the crawler's body cells (same setup as emberwing test).
        // If this setup does not contact the creature, both tests pass vacuously;
        // the crawler control must lose health to prove contact occurred.
        for cell in crawler.bodyCells {
            try run.testEnqueueMaterial(.lava, at: CellPosition(x: cell.x, y: cell.y + 1))
        }
        try run.testAdvanceSimulation()

        let initialHealth = run.creatures[0].health
        for _ in 0..<100 {
            try run.advance(horizontal: 0, jump: false)
        }
        // Fleshy (crawler) is NOT fire-immune: lava contact → fire damage + burning,
        // so health must drop below the emberwing control (which stays at max).
        XCTAssertLessThan(run.creatures[0].health, initialHealth,
            "Non-immune crawler should lose health in lava (positive control for emberwing test)")
        XCTAssertNotNil(run.creatures[0].statuses[.burning], "Non-immune should receive burning")
    }

    // MARK: - Species → defenseProfile mapping

    func testSpeciesProfileMapping() throws {
        // Verify all species map to expected profiles
        XCTAssertEqual(species("crawler").defenseProfile, "fleshy")
        XCTAssertEqual(species("scuttler").defenseProfile, "fleshy")
        XCTAssertEqual(species("bounder").defenseProfile, "fleshy")
        XCTAssertEqual(species("skitter").defenseProfile, "fleshy")
        XCTAssertEqual(species("slimeskimmer").defenseProfile, "fleshy")
        XCTAssertEqual(species("basher").defenseProfile, "armored")
        XCTAssertEqual(species("crystalstalker").defenseProfile, "mechanical")
        XCTAssertEqual(species("emberwing").defenseProfile, "elemental")
    }

    // MARK: - Status-bearing deterministic replay

    func testStatusBearingDeterministicReplay() throws {
        func runWithStatus(seed: UInt64) -> [UInt64] {
            let base = try! CaveRun(seed: seed, width: 256, height: 128)
            let ground = findSolidGround(in: base.world, near: base.world.spawn) ?? base.world.spawn
            let crawler = Creature(id: 1, kind: .crawler, position: ground)
            var run = CaveRun(
                seed: base.seed,
                size: base.size,
                world: base.world,
                character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200, y: base.world.spawn.y - 200)),
                outcome: .playing,
                simulation: base.simulation,
                fallLimit: base.fallLimit,
                creatures: [crawler],
                nextCreatureId: 2
            )
            // Apply burning and poison
            run.testApplyStatusToCreature(at: 0, StatusEffect(status: .burning, remainingTicks: 120, source: .materialFire, potency: 1))
            run.testApplyStatusToCreature(at: 0, StatusEffect(status: .poisoned, remainingTicks: 120, source: .materialAcid, potency: 1))

            var digests: [UInt64] = []
            for _ in 0..<30 {
                digests.append(run.sessionDigest)
                try! run.advance(horizontal: 0, jump: false)
            }
            return digests
        }

        let digests1 = runWithStatus(seed: 12345)
        let digests2 = runWithStatus(seed: 12345)

        for (i, (d1, d2)) in zip(digests1, digests2).enumerated() {
            XCTAssertEqual(d1, d2, "Tick \(i): sessionDigest mismatch with statuses")
        }
        // Ensure digests change over time (status durations decrease)
        for i in 1..<digests1.count {
            XCTAssertNotEqual(digests1[i], digests1[0], "Digest should change as statuses tick down")
        }
    }
}
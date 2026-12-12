import XCTest
@testable import SimulationCore

final class SpawnerNestTests: XCTestCase {

    // MARK: - Damage and Destruction

    func testDamageAndDestruction() {
        // Organic nest: baseMaxHealth = 120, material resistance = 5
        var nest = SpawnerNest(
            id: 1,
            position: .init(x: 10, y: 10),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 42
        )
        XCTAssertEqual(nest.maxHealth, 120)
        XCTAssertEqual(nest.health, 120)
        XCTAssertFalse(nest.destroyed)

        // Damage less than health, no kill (material resistance = 5)
        let killed1 = nest.applyDamage(50, source: .material)
        XCTAssertFalse(killed1)
        XCTAssertEqual(nest.health, 120 - max(0, 50 - 5)) // 120 - 45 = 75
        XCTAssertFalse(nest.destroyed)

        // Calculate exact raw damage needed to kill (accounting for resistance)
        // health = 75, material resistance = 5, need rawDamage - 5 >= 75 => rawDamage >= 80
        let rawDamageToKill = nest.health + (nest.nestKind.damageResistance[.material] ?? 0)
        let killed2 = nest.applyDamage(rawDamageToKill, source: .material)
        XCTAssertTrue(killed2)
        XCTAssertEqual(nest.health, 0)
        XCTAssertTrue(nest.destroyed)

        // Further damage on dead nest returns false
        let killed3 = nest.applyDamage(100, source: .material)
        XCTAssertFalse(killed3)
        XCTAssertEqual(nest.health, 0)

        // applyDamage(Int.max) saturates to zero without trapping
        nest = SpawnerNest(
            id: 5,
            position: .init(x: 10, y: 10),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 42
        )
        let killedIntMax = nest.applyDamage(Int.max, source: .material)
        XCTAssertTrue(killedIntMax)
        XCTAssertEqual(nest.health, 0)
        XCTAssertTrue(nest.destroyed)

        // applyDamage(0) is a no-op returning false
        nest = SpawnerNest(
            id: 6,
            position: .init(x: 10, y: 10),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 42
        )
        let noopZero = nest.applyDamage(0, source: .material)
        XCTAssertFalse(noopZero)
        XCTAssertEqual(nest.health, 120)

        // applyDamage(negative) is a no-op returning false
        nest = SpawnerNest(
            id: 7,
            position: .init(x: 10, y: 10),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 42
        )
        let noopNegative = nest.applyDamage(-50, source: .material)
        XCTAssertFalse(noopNegative)
        XCTAssertEqual(nest.health, 120)

        // Damage fully absorbed by resistance leaves health unchanged
        // Mechanical nest has explosion resistance = 25, so 20 explosion damage -> 0 effective
        nest = SpawnerNest(
            id: 8,
            position: .init(x: 10, y: 10),
            nestKind: .mechanical,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 42
        )
        let initialHealth = nest.health
        let absorbed = nest.applyDamage(20, source: .explosion)
        XCTAssertFalse(absorbed)
        XCTAssertEqual(nest.health, initialHealth, "Damage fully absorbed by resistance must leave health unchanged")

        // Test resistance reduces damage (projectile resistance = 0 for organic)
        nest = SpawnerNest(
            id: 2,
            position: .init(x: 10, y: 10),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 42
        )
        // Projectile resistance = 0, so 10 projectile damage -> 10 final
        let killed4 = nest.applyDamage(10, source: .projectile)
        XCTAssertFalse(killed4)
        XCTAssertEqual(nest.health, 110)

        // Test vulnerability increases damage (contact resistance = 2 for organic)
        nest = SpawnerNest(
            id: 3,
            position: .init(x: 10, y: 10),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 42
        )
        // Contact resistance = 2, so 10 contact damage -> 8 final
        let killed5 = nest.applyDamage(10, source: .contact)
        XCTAssertFalse(killed5)
        XCTAssertEqual(nest.health, 112)

        // Test maxHealthOverride
        nest = SpawnerNest(
            id: 4,
            position: .init(x: 10, y: 10),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            maxHealthOverride: 200,
            rngSeed: 42
        )
        XCTAssertEqual(nest.maxHealth, 200)
        XCTAssertEqual(nest.health, 200)
    }

    // MARK: - RNG Reproducibility and Isolation

    func testRngReproducibilityAndIsolation() {
        // Equal seeds produce equal sequences
        var nest1 = SpawnerNest(
            id: 1,
            position: .init(x: 0, y: 0),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 12345
        )
        var nest2 = SpawnerNest(
            id: 2,
            position: .init(x: 100, y: 100),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 12345
        )

        var seq1: [UInt64] = []
        var seq2: [UInt64] = []
        for _ in 0..<10 {
            seq1.append(nest1.advanceRNG())
            seq2.append(nest2.advanceRNG())
        }
        XCTAssertEqual(seq1, seq2, "Equal seeds must produce equal value sequences")

        // Different seeds produce different sequences after equal advance counts
        var nest3 = SpawnerNest(
            id: 3,
            position: .init(x: 0, y: 0),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 54321
        )
        var seq3: [UInt64] = []
        for _ in 0..<10 {
            seq3.append(nest3.advanceRNG())
        }
        XCTAssertNotEqual(seq1, seq3, "Different seeds must produce different value sequences after equal advances")

        // Advancing one nest does not change another nest's state or future sequence
        var nestA = SpawnerNest(
            id: 10,
            position: .init(x: 0, y: 0),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 999
        )
        var nestB = SpawnerNest(
            id: 11,
            position: .init(x: 100, y: 100),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 999
        )

        // Capture nestB's initial sequence (5 values)
        var seqBInitial: [UInt64] = []
        for _ in 0..<5 {
            seqBInitial.append(nestB.advanceRNG())
        }

        // Advance nestA many times
        for _ in 0..<20 {
            _ = nestA.advanceRNG()
        }

        // NestB's next 5 values must match what it would have produced without nestA being touched
        var seqBAfter: [UInt64] = []
        for _ in 0..<5 {
            seqBAfter.append(nestB.advanceRNG())
        }

        // Create a fresh nestB to get the expected continuation
        var nestBFresh = SpawnerNest(
            id: 11,
            position: .init(x: 100, y: 100),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 999
        )
        for _ in 0..<5 {
            _ = nestBFresh.advanceRNG() // skip first 5
        }
        var seqBExpected: [UInt64] = []
        for _ in 0..<5 {
            seqBExpected.append(nestBFresh.advanceRNG())
        }

        XCTAssertEqual(seqBAfter, seqBExpected, "Advancing nestA must not affect nestB's state or future sequence")
    }

    // MARK: - Tick Spawn Timer Contract

    func testTickSpawnTimerContract() {
        var nest = SpawnerNest(
            id: 1,
            position: .init(x: 10, y: 10),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 5,
            maxAliveCreatures: 3,
            initialSpawnTimer: 3,
            rngSeed: 42
        )

        // Timer at 3: tick -> 2, returns false
        XCTAssertFalse(nest.tickSpawnTimer())
        XCTAssertEqual(nest.spawnTimer, 2)

        // Timer at 2: tick -> 1, returns false
        XCTAssertFalse(nest.tickSpawnTimer())
        XCTAssertEqual(nest.spawnTimer, 1)

        // Timer at 1: tick -> 0, returns TRUE (1→0 transition)
        XCTAssertTrue(nest.tickSpawnTimer())
        XCTAssertEqual(nest.spawnTimer, 0)

        // Timer at 0: tick -> 0, returns false (no underflow)
        XCTAssertFalse(nest.tickSpawnTimer())
        XCTAssertEqual(nest.spawnTimer, 0)

        // Multiple calls at 0 always return false
        for _ in 0..<5 {
            XCTAssertFalse(nest.tickSpawnTimer())
            XCTAssertEqual(nest.spawnTimer, 0)
        }
    }

    // MARK: - Reset Spawn Timer

    func testResetSpawnTimer() {
        var nest = SpawnerNest(
            id: 1,
            position: .init(x: 10, y: 10),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 42
        )

        // Advance timer partially
        for _ in 0..<20 {
            _ = nest.tickSpawnTimer()
        }
        XCTAssertEqual(nest.spawnTimer, 10)

        // Reset
        nest.resetSpawnTimer()
        XCTAssertEqual(nest.spawnTimer, 60)

        // Reset from 0 (create new nest with initialSpawnTimer 0)
        var nestFromZero = SpawnerNest(
            id: 2,
            position: .init(x: 10, y: 10),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 0,
            rngSeed: 42
        )
        XCTAssertEqual(nestFromZero.spawnTimer, 0)
        nestFromZero.resetSpawnTimer()
        XCTAssertEqual(nestFromZero.spawnTimer, 60)

        // Different interval
        var nest2 = SpawnerNest(
            id: 3,
            position: .init(x: 10, y: 10),
            nestKind: .crystal,
            roster: [],
            spawnIntervalTicks: 120,
            maxAliveCreatures: 5,
            initialSpawnTimer: 10,
            rngSeed: 42
        )
        nest2.resetSpawnTimer()
        XCTAssertEqual(nest2.spawnTimer, 120)
    }

    // MARK: - Initial Spawn Timer Clamping

    func testInitialSpawnTimerClamping() {
        // Negative clamps to 0
        var nest = SpawnerNest(
            id: 1,
            position: .init(x: 10, y: 10),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: -10,
            rngSeed: 42
        )
        XCTAssertEqual(nest.spawnTimer, 0)

        // Within range stays as-is
        nest = SpawnerNest(
            id: 2,
            position: .init(x: 10, y: 10),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 42
        )
        XCTAssertEqual(nest.spawnTimer, 30)

        // Values exceeding interval are NOT clamped (spec only clamps negative)
        nest = SpawnerNest(
            id: 3,
            position: .init(x: 10, y: 10),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 100,
            rngSeed: 42
        )
        XCTAssertEqual(nest.spawnTimer, 100)

        // Exactly at interval
        nest = SpawnerNest(
            id: 4,
            position: .init(x: 10, y: 10),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 60,
            rngSeed: 42
        )
        XCTAssertEqual(nest.spawnTimer, 60)

        // Default (nil) uses full interval
        nest = SpawnerNest(
            id: 5,
            position: .init(x: 10, y: 10),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            rngSeed: 42
        )
        XCTAssertEqual(nest.spawnTimer, 60)
    }

    // MARK: - Nest Kind Distinctness

    func testNestKindDistinctness() {
        let organic = SpawnerNest.NestKind.organic
        let crystal = SpawnerNest.NestKind.crystal
        let mechanical = SpawnerNest.NestKind.mechanical

        // Base max health distinct
        XCTAssertEqual(organic.baseMaxHealth, 120)
        XCTAssertEqual(crystal.baseMaxHealth, 180)
        XCTAssertEqual(mechanical.baseMaxHealth, 200)
        XCTAssertNotEqual(organic.baseMaxHealth, crystal.baseMaxHealth)
        XCTAssertNotEqual(crystal.baseMaxHealth, mechanical.baseMaxHealth)

        // Size distinct
        XCTAssertEqual(organic.size.x, 3)
        XCTAssertEqual(organic.size.y, 3)
        XCTAssertEqual(crystal.size.x, 5)
        XCTAssertEqual(crystal.size.y, 5)
        XCTAssertEqual(mechanical.size.x, 4)
        XCTAssertEqual(mechanical.size.y, 4)

        // Damage resistance maps distinct
        let organicResist = organic.damageResistance
        let crystalResist = crystal.damageResistance
        let mechanicalResist = mechanical.damageResistance

        XCTAssertNotEqual(organicResist, crystalResist)
        XCTAssertNotEqual(crystalResist, mechanicalResist)
        XCTAssertNotEqual(organicResist, mechanicalResist)

        // Specific resistance values differ
        XCTAssertEqual(organicResist[.material], 5)
        XCTAssertEqual(crystalResist[.material], 10)
        XCTAssertEqual(mechanicalResist[.material], 0)

        XCTAssertEqual(organicResist[.projectile], 0)
        XCTAssertEqual(crystalResist[.projectile], 5)
        XCTAssertEqual(mechanicalResist[.projectile], 10)

        XCTAssertEqual(organicResist[.explosion], 0)
        XCTAssertEqual(crystalResist[.explosion], 0)
        XCTAssertEqual(mechanicalResist[.explosion], 25)

        XCTAssertEqual(organicResist[.contact], 2)
        XCTAssertEqual(crystalResist[.contact], 0)
        XCTAssertEqual(mechanicalResist[.contact], 5)

        // All damage sources present in each map
        let allDamageSources: [Creature.DamageSource] = [.material, .projectile, .explosion, .contact]
        for kind in [organic, crystal, mechanical] {
            for dmgType in allDamageSources {
                XCTAssertNotNil(kind.damageResistance[dmgType], "\(kind) missing resistance for \(dmgType)")
            }
        }
    }

    // MARK: - Sendable and Equatable

    func testSendableEquatable() {
        let nest1 = SpawnerNest(
            id: 1,
            position: .init(x: 10, y: 10),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 42
        )
        let nest2 = SpawnerNest(
            id: 1,
            position: .init(x: 10, y: 10),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 42
        )
        let nest3 = SpawnerNest(
            id: 2,
            position: .init(x: 10, y: 10),
            nestKind: .crystal,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 42
        )

        // Equatable: same values -> equal
        XCTAssertEqual(nest1, nest2)

        // Equatable: different kind -> not equal
        XCTAssertNotEqual(nest1, nest3)

        // Equatable: different position -> not equal
        let nest4 = SpawnerNest(
            id: 3,
            position: .init(x: 20, y: 20),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 42
        )
        XCTAssertNotEqual(nest1, nest4)

        // Equatable: different id -> not equal
        let nest5 = SpawnerNest(
            id: 999,
            position: .init(x: 10, y: 10),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 42
        )
        XCTAssertNotEqual(nest1, nest5)

        // Equatable: different rngSeed -> not equal
        let nest6 = SpawnerNest(
            id: 4,
            position: .init(x: 10, y: 10),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 999
        )
        XCTAssertNotEqual(nest1, nest6)

        // Sendable: can be captured in async context (compile-time check)
        let _: @Sendable () -> SpawnerNest = { nest1 }

        // Test aliveCreatureIds sorting for deterministic digests
        var nest = SpawnerNest(
            id: 5,
            position: .init(x: 10, y: 10),
            nestKind: .organic,
            roster: [],
            spawnIntervalTicks: 60,
            maxAliveCreatures: 3,
            initialSpawnTimer: 30,
            rngSeed: 42
        )
        nest.addCreature(100)
        nest.addCreature(50)
        nest.addCreature(200)
        let sortedIds = Array(nest.aliveCreatureIds).sorted()
        XCTAssertEqual(sortedIds, [50, 100, 200])

        nest.removeCreature(100)
        let sortedAfterRemoval = Array(nest.aliveCreatureIds).sorted()
        XCTAssertEqual(sortedAfterRemoval, [50, 200])

        // Duplicate add is idempotent
        nest.addCreature(50)
        XCTAssertEqual(Array(nest.aliveCreatureIds).sorted(), [50, 200])
    }
}

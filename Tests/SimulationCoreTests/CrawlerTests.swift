/// Tests for the generic Creature entity and the first enemy: the crawler.
/// Covers AI state transitions, material hazards, water quenching, death blood,
/// projectile and explosion damage, spawn validity/separability, and replay.
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class CrawlerTests: XCTestCase {
    // MARK: - Helpers

    private func flatFloor(_ cell: CellPosition) -> Material {
        cell.y == -1 ? .solid : .empty
    }

    private func farPlayer() -> (position: CellPosition, body: BodyShape) {
        (CellPosition(x: 100, y: 100), .empty)
    }

    private func makeRun(creatures: [Creature],
                         character: FixtureCharacter? = nil) throws -> CaveRun {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)  // Pin to 256×128: test scenario sized for small world; default is now 1024×512
        let distant = character ?? FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                                          y: base.world.spawn.y - 200))
        return CaveRun(
            seed: base.seed,
            size: base.size,
            world: base.world,
            character: distant,
            outcome: .playing,
            simulation: base.simulation,
            fallLimit: base.fallLimit,
            creatures: creatures,
            nextCreatureId: UInt64(creatures.count + 1)
        )
    }

    // MARK: - AI transitions

    func testIdleToChaseWhenPlayerDetected() {
        var crawler = Creature(id: 1, kind: .crawler, position: CellPosition(x: 0, y: 0))
        let player = farPlayer()
        let result = crawler.advance(bounds: Simulation.coordinateBounds,
                                     materialAt: flatFloor,
                                     characterPosition: CellPosition(x: 0, y: 20),
                                     characterBody: player.body)
        XCTAssertEqual(crawler.state, .chase)
        XCTAssertFalse(result.contact)
    }

    func testIdleToWanderAfterIdleTicks() {
        var crawler = Creature(id: 2, kind: .crawler, position: CellPosition(x: 0, y: 0))
        let player = farPlayer()
        for _ in 0..<Creature.idleTicksBeforeWander {
            crawler.advance(bounds: Simulation.coordinateBounds,
                            materialAt: flatFloor,
                            characterPosition: player.position,
                            characterBody: player.body)
        }
        XCTAssertEqual(crawler.state, .wander)
    }

    func testWanderToChaseWhenPlayerAppears() {
        var crawler = Creature(id: 3, kind: .crawler, position: CellPosition(x: 0, y: 0))
        let player = farPlayer()
        for _ in 0..<Creature.idleTicksBeforeWander {
            crawler.advance(bounds: Simulation.coordinateBounds,
                            materialAt: flatFloor,
                            characterPosition: player.position,
                            characterBody: player.body)
        }
        XCTAssertEqual(crawler.state, .wander)

        crawler.advance(bounds: Simulation.coordinateBounds,
                        materialAt: flatFloor,
                        characterPosition: CellPosition(x: 0, y: 20),
                        characterBody: player.body)
        XCTAssertEqual(crawler.state, .chase)
    }

    func testContactTransitionsToAttack() {
        var crawler = Creature(id: 4, kind: .crawler, position: CellPosition(x: 0, y: 0))
        let body = BodyShape.box(CellRect(minX: 0, minY: 0, maxX: 0, maxY: 0))
        let result = crawler.advance(bounds: Simulation.coordinateBounds,
                                     materialAt: flatFloor,
                                     characterPosition: CellPosition(x: 0, y: 0),
                                     characterBody: body)
        XCTAssertTrue(result.contact)
        XCTAssertEqual(crawler.state, .attack)
    }

    // MARK: - Material hazards

    func testLavaDamageAndCooldown() {
        var crawler = Creature(id: 5, kind: .crawler, position: CellPosition(x: 0, y: 0))
        func lava(_ cell: CellPosition) -> Material {
            if cell.y == -1 { return .solid }
            if (0..<4).contains(cell.x), (0..<3).contains(cell.y) { return .lava }
            return .empty
        }
        let player = farPlayer()

        let first = crawler.advance(bounds: Simulation.coordinateBounds,
                                    materialAt: lava,
                                    characterPosition: player.position,
                                    characterBody: player.body)
        XCTAssertEqual(first.materialDamage, 2)
        XCTAssertEqual(crawler.health, 1)
        XCTAssertEqual(crawler.damageCooldown, crawler.materialDamageCooldown)
        XCTAssertTrue(crawler.statuses[.burning] != nil)

        let second = crawler.advance(bounds: Simulation.coordinateBounds,
                                     materialAt: lava,
                                     characterPosition: player.position,
                                     characterBody: player.body)
        // Cooldown blocks lava material damage, but burning periodic damage (1 per tick)
        // from the first hit still applies and kills the crawler.
        XCTAssertEqual(second.materialDamage, 0, "Cooldown must block lava material damage")
        XCTAssertEqual(crawler.health, 0, "Burning periodic damage applies despite cooldown")
    }

    func testWaterQuenchesBurning() {
        var crawler = Creature(id: 6, kind: .crawler, position: CellPosition(x: 0, y: 0))
        crawler.statuses.apply(StatusEffect(status: .burning, remainingTicks: 120, source: .materialFire, potency: 1))
        func water(_ cell: CellPosition) -> Material {
            if cell.y == -1 { return .solid }
            if (0..<4).contains(cell.x), (0..<3).contains(cell.y) { return .water }
            return .empty
        }
        let player = farPlayer()
        crawler.advance(bounds: Simulation.coordinateBounds,
                        materialAt: water,
                        characterPosition: player.position,
                        characterBody: player.body)
        XCTAssertFalse(crawler.statuses[.burning] != nil)
    }

    func testBuriedCrawlerIsRemoved() {
        var crawler = Creature(id: 7, kind: .crawler, position: CellPosition(x: 0, y: 0))
        func buried(_ cell: CellPosition) -> Material {
            if cell.y == -1 { return .solid }
            if (0..<4).contains(cell.x), (0..<3).contains(cell.y) { return .solid }
            return .empty
        }
        let player = farPlayer()
        let result = crawler.advance(bounds: Simulation.coordinateBounds,
                                     materialAt: buried,
                                     characterPosition: player.position,
                                     characterBody: player.body)
        XCTAssertTrue(result.died)
        XCTAssertFalse(crawler.alive)
    }

    // MARK: - Spawn generation

    /// Most creatures the level 1 roster may place: the sum of its budgets.
    private func levelOneRosterBudget(height: Int) -> Int {
        CaveBiomeRoster.config(forLevel: 1, height: height).creatureRoster.map(\.countBudget).reduce(0, +)
    }

    func testSpawnGenerationDeterministicAndValid() throws {
        let width = 256
        let height = 128
        let first = try CaveRun(seed: DailyWorld.seed, width: width, height: height)
        let second = try CaveRun(seed: DailyWorld.seed, width: width, height: height)

        XCTAssertEqual(first.creatures.map(\.position), second.creatures.map(\.position))
        let allowed = 3...levelOneRosterBudget(height: height)
        XCTAssertTrue(allowed.contains(first.creatures.count),
                      "Expected \(allowed) creatures, got \(first.creatures.count)")

        for (index, crawler) in first.creatures.enumerated() {
            XCTAssertEqual(crawler.id, UInt64(index + 1))
            XCTAssertTrue([Creature.Kind.crawler, .scuttler, .bounder, .slimeskimmer,
                           .cowardmite, .healmender].contains(crawler.kind),
                          "Unexpected kind \(crawler.kind)")
            XCTAssertEqual(crawler.health, crawler.maxHealth)

            let species = SimulationCore.species(for: crawler.kind)
            let isLiquidKind = species.movementMode == .swimmer
            for dx in 0..<crawler.width {
                let support = CellPosition(x: crawler.position.x + dx, y: crawler.position.y - 1)
                if isLiquidKind {
                    XCTAssertNotEqual(first.world.material(at: support), .empty,
                                      "\(crawler.kind) \(index) missing floor at \(support)")
                } else {
                    XCTAssertTrue(first.world.material(at: support).blocksCharacter,
                                  "\(crawler.kind) \(index) missing floor at \(support)")
                }
            }
            for cell in crawler.bodyCells {
                XCTAssertEqual(first.world.material(at: cell), .empty,
                               "Crawler \(index) body cell \(cell) is not empty")
            }

            let distance = max(abs(crawler.position.x - first.world.spawn.x),
                               abs(crawler.position.y - first.world.spawn.y))
            XCTAssertGreaterThanOrEqual(distance, 10)
            XCTAssertGreaterThan(crawler.position.y, first.fallLimit)
        }
    }

    func testSpawnGenerationDiffersAcrossSeeds() throws {
        let first = try CaveRun(seed: DailyWorld.seeds[0], width: 256, height: 128)  // Pin to 256×128: test scenario sized for small world; default is now 1024×512
        let other = try CaveRun(seed: DailyWorld.seeds[1], width: 256, height: 128)  // Pin to 256×128: test scenario sized for small world; default is now 1024×512
        XCTAssertNotEqual(first.creatures.map(\.position), other.creatures.map(\.position))
    }

    func testSpawnGenerationAtSmallWorldSize() throws {
        let run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let allowed = 3...levelOneRosterBudget(height: 128)
        XCTAssertTrue(allowed.contains(run.creatures.count),
                      "Expected \(allowed) creatures at 256×128, got \(run.creatures.count)")
        for crawler in run.creatures {
            let species = SimulationCore.species(for: crawler.kind)
            let isLiquidKind = species.movementMode == .swimmer
            for dx in 0..<crawler.width {
                let support = CellPosition(x: crawler.position.x + dx, y: crawler.position.y - 1)
                let floorMaterial = run.world.material(at: support)
                if isLiquidKind {
                    // Liquid kinds (slimeskimmer) require non-empty floor; inSlime/inWater rules
                    // prefer slime/water but level 1 Mossy Surface may not have slime at spawn
                    // positions. Deeper biomes (level 4 Flooded Galleries, level 6 Fungal
                    // Hollow) reliably provide slime/water floors.
                    XCTAssertNotEqual(floorMaterial, .empty,
                                      "Expected non-empty floor for \(crawler.kind), got empty")
                } else {
                    XCTAssertTrue(floorMaterial.blocksCharacter,
                                  "Expected solid floor for \(crawler.kind), got \(floorMaterial)")
                }
            }
        }
    }

    // MARK: - Damage integration through CaveRun

    func testProjectileHitDamagesAndKillsCrawler() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)  // Pin to 256×128: test scenario sized for small world; default is now 1024×512
        let spawn = base.world.spawn
        let crawler = Creature(id: 1, kind: .crawler, position: spawn)
        var run = try makeRun(creatures: [crawler])

        let path = [spawn, CellPosition(x: spawn.x + 1, y: spawn.y)]
        for expectedHealth in [2, 1, 0] {
            run.testInjectDamage(projectilePaths: [(projectileId: 1, cells: path, damageType: .physical, damageBonus: 0, owner: .player)], explosions: [])
            run.advanceCreatures()
            XCTAssertEqual(run.creatures[0].health, expectedHealth)
        }
        XCTAssertFalse(run.creatures[0].alive)

        // Death blood is enqueued for the next tick through the material path.
        try run.testAdvanceSimulation()
        let feetY = spawn.y
        let hasBlood = (spawn.x - 1...spawn.x + 3).contains { x in
            (feetY - 1...feetY + 1).contains { y in
                run.simulation.materialForGameplay(at: CellPosition(x: x, y: y)) == .blood
            }
        }
        XCTAssertTrue(hasBlood, "Expected death blood near \(spawn)")
    }

    func testExplosionDamageKillsCrawler() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)  // Pin to 256×128: test scenario sized for small world; default is now 1024×512
        let spawn = base.world.spawn
        var crawler = Creature(id: 1, kind: .crawler, position: spawn)
        crawler.health = 2
        var run = try makeRun(creatures: [crawler])

        run.testInjectDamage(projectilePaths: [],
                             explosions: [ExplosionDamageEvent(center: spawn, power: 10, radius: 10, tick: 1)])
        run.advanceCreatures()

        XCTAssertEqual(run.creatures[0].health, 0)
        XCTAssertFalse(run.creatures[0].alive)
        XCTAssertEqual(run.creatures[0].lastDamageSource, .explosion)
    }

    func testExplosionOutOfRangeDoesNotDamage() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)  // Pin to 256×128: test scenario sized for small world; default is now 1024×512
        let spawn = base.world.spawn
        let crawler = Creature(id: 1, kind: .crawler, position: spawn)
        var run = try makeRun(creatures: [crawler])

        run.testInjectDamage(projectilePaths: [],
                             explosions: [ExplosionDamageEvent(
                                center: CellPosition(x: spawn.x + 20, y: spawn.y), power: 10, radius: 10,
                                tick: 1)])
        run.advanceCreatures()

        XCTAssertEqual(run.creatures[0].health, crawler.maxHealth)
        XCTAssertTrue(run.creatures[0].alive)
    }

    func testContactDamagesPlayerThroughAdvance() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)  // Pin to 256×128: test scenario sized for small world; default is now 1024×512
        let spawn = base.world.spawn
        let crawler = Creature(id: 1, kind: .crawler, position: spawn)
        var run = try makeRun(creatures: [crawler], character: base.character)

        try run.advance(horizontal: 0, jump: false)

        XCTAssertEqual(run.health, base.maxHealth - 6)
        XCTAssertEqual(run.creatures[0].bitePauseRemaining, 20)
        XCTAssertEqual(run.creatures[0].state, .attack)
    }

    // MARK: - Replay

    func testCreatureReplayIsDeterministic() throws {
        func replay(seed: UInt64) throws -> [Creature] {
            var run = try CaveRun(seed: seed, width: 256, height: 128)
            for tick in 1...120 {
                try run.advance(horizontal: tick <= CaveSpawnTemplate.walkOffSteps ? -1 : 0, jump: false)
            }
            return run.creatures
        }

        let first = try replay(seed: 42)
        let second = try replay(seed: 42)
        XCTAssertEqual(first, second)
    }
}

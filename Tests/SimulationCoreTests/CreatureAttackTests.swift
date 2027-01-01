/// Tests for creature attack archetypes: wind-up telegraphs, cooldowns,
/// line-of-sight, projectile/explosion spawning, healing, and fleeing.
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class CreatureAttackTests: XCTestCase {

    // MARK: - Helpers

    private func flatFloor(_ cell: CellPosition) -> Material {
        cell.y == -1 ? .solid : .empty
    }

    private func playerBody() -> BodyShape {
        .box(CellRect(minX: 10, minY: 0, maxX: 11, maxY: 1))
    }

    private func spawnCreature(_ kind: Creature.Kind, at position: CellPosition) -> Creature {
        Creature(id: 1, kind: kind, position: position)
    }

    // MARK: - AimedBolt (spitling)

    func testAimedBoltWindsUpBeforeFiring() {
        var creature = spawnCreature(.spitling, at: CellPosition(x: 0, y: 0))
        let playerPos = CellPosition(x: 10, y: 0)

        // First tick: should start wind-up (state = .windingUp)
        let r1 = creature.advance(
            bounds: Simulation.coordinateBounds,
            materialAt: flatFloor,
            characterPosition: playerPos,
            characterBody: playerBody()
        )
        XCTAssertEqual(creature.state, .windingUp)
        XCTAssertEqual(creature.windUpRemaining, 3) // windUpTicks=3, set on first tick
        XCTAssertEqual(r1.projectileSpawns.count, 0)

        // Second tick: still winding up
        let r2 = creature.advance(
            bounds: Simulation.coordinateBounds,
            materialAt: flatFloor,
            characterPosition: playerPos,
            characterBody: playerBody()
        )
        XCTAssertEqual(creature.state, .windingUp)
        XCTAssertEqual(creature.windUpRemaining, 2)
        XCTAssertEqual(r2.projectileSpawns.count, 0)

        // Third tick: still winding up
        let r3 = creature.advance(
            bounds: Simulation.coordinateBounds,
            materialAt: flatFloor,
            characterPosition: playerPos,
            characterBody: playerBody()
        )
        XCTAssertEqual(creature.state, .windingUp)
        XCTAssertEqual(creature.windUpRemaining, 1)
        XCTAssertEqual(r3.projectileSpawns.count, 0)

        // Fourth tick: wind-up complete, projectile spawned
        let r4 = creature.advance(
            bounds: Simulation.coordinateBounds,
            materialAt: flatFloor,
            characterPosition: playerPos,
            characterBody: playerBody()
        )
        XCTAssertEqual(creature.state, .chase)
        XCTAssertEqual(creature.windUpRemaining, 0)
        XCTAssertEqual(creature.attackCooldownRemaining, species(for: .spitling).attackCooldown)
        XCTAssertEqual(r4.projectileSpawns.count, 1)
        XCTAssertEqual(r4.projectileSpawns[0].blueprintId, "firebolt")
    }

    func testAimedBoltRequiresLineOfSight() {
        var creature = spawnCreature(.spitling, at: CellPosition(x: 0, y: 0))
        let playerPos = CellPosition(x: 30, y: 0)

        // Solid rock on the LOS path between creature and player blocks LOS.
        // Creature body covers y=0,1; the wall from y=2 up to the row the
        // sight line ends in, her centre, does not overlap.
        func blockingFloor(_ cell: CellPosition) -> Material {
            if cell.y == -1 { return .solid }
            if (2...FixtureCharacter.height / 2).contains(cell.y), (5...25).contains(cell.x) { return .solid }
            return .empty
        }

        let result = creature.advance(
            bounds: Simulation.coordinateBounds,
            materialAt: blockingFloor,
            characterPosition: playerPos,
            characterBody: playerBody()
        )
        XCTAssertEqual(creature.state, .chase) // no wind-up started due to LOS
        XCTAssertEqual(result.projectileSpawns.count, 0)
    }

    func testAimedBoltCooldownPreventsRapidFire() {
        var creature = spawnCreature(.spitling, at: CellPosition(x: 0, y: 0))
        let playerPos = CellPosition(x: 10, y: 0)

        // Fire first shot (windUpTicks=3 means 4 ticks to fire)
        for _ in 0..<4 {
            creature.advance(
                bounds: Simulation.coordinateBounds,
                materialAt: flatFloor,
                characterPosition: playerPos,
                characterBody: playerBody()
            )
        }
        XCTAssertEqual(creature.attackCooldownRemaining, species(for: .spitling).attackCooldown)

        // While on cooldown, no new wind-up even though player is visible
        for _ in 0..<5 {
            creature.advance(
                bounds: Simulation.coordinateBounds,
                materialAt: flatFloor,
                characterPosition: playerPos,
                characterBody: playerBody()
            )
        }
        // Cooldown still active after 5 ticks (30 total)
        XCTAssertTrue(creature.attackCooldownRemaining > 0)
    }

    // MARK: - Burst (burstback)

    func testBurstFiresThreeProjectiles() {
        var creature = spawnCreature(.burstback, at: CellPosition(x: 0, y: 0))
        let playerPos = CellPosition(x: 10, y: 0)

        // Wind up for burstback.windUpTicks = 4, takes 5 ticks to fire
        for _ in 0..<4 {
            creature.advance(
                bounds: Simulation.coordinateBounds,
                materialAt: flatFloor,
                characterPosition: playerPos,
                characterBody: playerBody()
            )
        }

        // The wind-up ends on the fifth call: center + left + right spread.
        let firing = creature.advance(
            bounds: Simulation.coordinateBounds,
            materialAt: flatFloor,
            characterPosition: playerPos,
            characterBody: playerBody()
        )
        XCTAssertEqual(firing.projectileSpawns.count, 3)
        XCTAssertEqual(creature.state, .chase)
        XCTAssertEqual(creature.windUpRemaining, 0)

        let following = creature.advance(
            bounds: Simulation.coordinateBounds,
            materialAt: flatFloor,
            characterPosition: playerPos,
            characterBody: playerBody()
        )
        XCTAssertEqual(following.projectileSpawns.count, 0)
    }

    func testBurstProducesThreeProjectilesOnWindupComplete() {
        var creature = spawnCreature(.burstback, at: CellPosition(x: 0, y: 0))
        let playerPos = CellPosition(x: 10, y: 0)

        var fireTicks = 0
        for _ in 0..<10 {
            let result = creature.advance(
                bounds: Simulation.coordinateBounds,
                materialAt: flatFloor,
                characterPosition: playerPos,
                characterBody: playerBody()
            )
            fireTicks += result.projectileSpawns.count
        }

        // burstback: windUpTicks=4, so fires on tick 4 (0-indexed: ticks 0-3 wind up, tick 4 fires)
        // Then cooldown=45, so won't fire again within 10 ticks
        XCTAssertEqual(fireTicks, 3)
    }

    // MARK: - ChargeDash (chargeshade)

    func testChargeDashRequiresAlignment() {
        var creature = spawnCreature(.chargeshade, at: CellPosition(x: 0, y: 0))
        let playerPos = CellPosition(x: 10, y: 5) // not aligned in Y

        let result = creature.advance(
            bounds: Simulation.coordinateBounds,
            materialAt: flatFloor,
            characterPosition: playerPos,
            characterBody: playerBody()
        )
        XCTAssertNil(result.chargeDash)
        XCTAssertNotEqual(creature.state, .windingUp)
    }

    func testChargeDashDashesOnWindupComplete() {
        var creature = spawnCreature(.chargeshade, at: CellPosition(x: 0, y: 0))
        let playerPos = CellPosition(x: 10, y: 0) // aligned

        // Wind up for chargeshade.windUpTicks = 4 ticks (fires on 5th advance)
        for tick in 0..<5 {
            let result = creature.advance(
                bounds: Simulation.coordinateBounds,
                materialAt: flatFloor,
                characterPosition: playerPos,
                characterBody: playerBody()
            )
            if tick == 4 {
                // Wind-up complete, charge dash should execute
                XCTAssertNotNil(result.chargeDash)
                XCTAssertEqual(result.chargeDash?.direction, 1) // player is to the right
            }
        }
        XCTAssertEqual(creature.state, .chase)
        XCTAssertEqual(creature.windUpRemaining, 0)
    }

    // MARK: - SuicideBlast (suicidegrub)

    func testSuicideBlastExplodesAndDies() {
        var creature = spawnCreature(.suicidegrub, at: CellPosition(x: 0, y: 0))
        let playerPos = CellPosition(x: 3, y: 0) // within 2 cells of the centre
        let body = BodyShape.box(FixtureCharacter(position: playerPos).bodyRect)

        // Wind up for suicidegrub.windUpTicks = 4 ticks (fires on 5th advance)
        for tick in 0..<5 {
            let result = creature.advance(
                bounds: Simulation.coordinateBounds,
                materialAt: flatFloor,
                characterPosition: playerPos,
                characterBody: body
            )
            if tick == 4 {
                // Wind-up complete: explosion spawns and creature dies
                XCTAssertEqual(result.explosionSpawns.count, 1)
                XCTAssertFalse(creature.alive)
                XCTAssertTrue(result.died)
                XCTAssertEqual(creature.state, .dead)
            }
        }
    }

    func testSuicideBlastRequiresCloseProximity() {
        var creature = spawnCreature(.suicidegrub, at: CellPosition(x: 0, y: 0))
        let playerPos = CellPosition(x: 10, y: 0) // too far

        let result = creature.advance(
            bounds: Simulation.coordinateBounds,
            materialAt: flatFloor,
            characterPosition: playerPos,
            characterBody: playerBody()
        )
        XCTAssertEqual(result.explosionSpawns.count, 0)
        XCTAssertTrue(creature.alive)
    }

    // MARK: - StationaryTurret (turretmoth)

    func testStationaryTurretDoesNotMove() {
        var creature = spawnCreature(.turretmoth, at: CellPosition(x: 5, y: 5))
        let playerPos = CellPosition(x: 20, y: 5)

        let originalPos = creature.position
        for _ in 0..<10 {
            creature.advance(
                bounds: Simulation.coordinateBounds,
                materialAt: flatFloor,
                characterPosition: playerPos,
                characterBody: playerBody()
            )
        }
        XCTAssertEqual(creature.position, originalPos)
    }

    func testStationaryTurretFiresWithTelegraph() {
        var creature = spawnCreature(.turretmoth, at: CellPosition(x: 5, y: 0))
        let playerPos = CellPosition(x: 20, y: 0)

        // Wind up for turretmoth.windUpTicks = 4 ticks (fires on 5th advance)
        var fireCount = 0
        for _ in 0..<8 {
            let result = creature.advance(
                bounds: Simulation.coordinateBounds,
                materialAt: flatFloor,
                characterPosition: playerPos,
                characterBody: playerBody()
            )
            fireCount += result.projectileSpawns.count
        }

        // turretmoth: windUpTicks=4, fires on 5th advance (tick index 4)
        // Then cooldown=35, won't fire again within 8 ticks
        XCTAssertEqual(fireCount, 1)
        XCTAssertEqual(creature.position, CellPosition(x: 5, y: 0)) // didn't move
    }

    // MARK: - AllyHealer (healmender)

    func testAllyHealerHealsNearbyAlly() {
        var healer = spawnCreature(.healmender, at: CellPosition(x: 0, y: 0))
        var ally = spawnCreature(.crawler, at: CellPosition(x: 2, y: 0))
        ally.health = 1 // damage the ally

        let playerPos = CellPosition(x: 100, y: 100) // far away
        
        // Wind up for healmender.windUpTicks = 3 ticks (heals on 4th advance)
        var healRequested = false
        for _ in 0..<4 {
            let result = healer.advance(
                bounds: Simulation.coordinateBounds,
                materialAt: flatFloor,
                characterPosition: playerPos,
                characterBody: playerBody()
            )
            healRequested = result.healRequested
        }

        XCTAssertTrue(healRequested)
    }

    func testAllyHealerDoesNotAttackPlayer() {
        var healer = spawnCreature(.healmender, at: CellPosition(x: 0, y: 0))
        let playerPos = CellPosition(x: 10, y: 0)

        let result = healer.advance(
            bounds: Simulation.coordinateBounds,
            materialAt: flatFloor,
            characterPosition: playerPos,
            characterBody: playerBody()
        )
        XCTAssertEqual(result.projectileSpawns.count, 0)
        XCTAssertEqual(result.explosionSpawns.count, 0)
    }

    // MARK: - CowardFlee (cowardmite)

    func testCowardFleesBelowHealthThreshold() {
        var coward = spawnCreature(.cowardmite, at: CellPosition(x: 0, y: 0))
        coward.health = 1 // maxHealth=2, threshold=0.5, so 1 <= 1 triggers flee

        let playerPos = CellPosition(x: 10, y: 0)
        let result = coward.advance(
            bounds: Simulation.coordinateBounds,
            materialAt: flatFloor,
            characterPosition: playerPos,
            characterBody: playerBody()
        )
        XCTAssertEqual(coward.state, .fleeing)
        XCTAssertEqual(result.projectileSpawns.count, 0)
    }

    func testCowardDoesNotFleeAboveThreshold() {
        var coward = spawnCreature(.cowardmite, at: CellPosition(x: 0, y: 0))
        coward.health = 2 // maxHealth=2, threshold=0.5, so 2 > 1 doesn't trigger flee

        let playerPos = CellPosition(x: 10, y: 0)
        _ = coward.advance(
            bounds: Simulation.coordinateBounds,
            materialAt: flatFloor,
            characterPosition: playerPos,
            characterBody: playerBody()
        )
        XCTAssertNotEqual(coward.state, .fleeing)
    }

    // MARK: - Deterministic replay

    func testDeterministicReplay() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let playerPos = CellPosition(x: base.world.spawn.x + 200, y: base.world.spawn.y - 200)

        let spitling = Creature(id: 1, kind: .spitling, position: CellPosition(x: 0, y: 0))

        var ra = CaveRun(
            seed: base.seed, size: base.size, world: base.world,
            character: FixtureCharacter(position: playerPos),
            outcome: .playing, simulation: base.simulation,
            fallLimit: base.fallLimit, creatures: [spitling],
            nextCreatureId: 2
        )
        var rb = CaveRun(
            seed: base.seed, size: base.size, world: base.world,
            character: FixtureCharacter(position: playerPos),
            outcome: .playing, simulation: base.simulation,
            fallLimit: base.fallLimit,
            creatures: [Creature(id: 1, kind: .spitling, position: CellPosition(x: 0, y: 0))],
            nextCreatureId: 2
        )

        for _ in 0..<20 {
            ra.advanceCreatures()
            rb.advanceCreatures()
            XCTAssertEqual(ra.creatures.count, rb.creatures.count)
            for i in ra.creatures.indices {
                XCTAssertEqual(ra.creatures[i], rb.creatures[i])
            }
        }
    }
}

import XCTest
@testable import SimulationCore

final class ProjectileEntityTests: XCTestCase {

    // MARK: - Helper

    private func makeSimulation() -> Simulation {
        Simulation(seed: 12345)
    }

    private func fireboltBlueprint() -> ProjectileBlueprint {
        RecipeRegistry.blueprintById["firebolt"]!
    }

    private func sparkBlueprint() -> ProjectileBlueprint {
        RecipeRegistry.blueprintById["spark"]!
    }

    private func waterjetBlueprint() -> ProjectileBlueprint {
        RecipeRegistry.blueprintById["waterjet"]!
    }

    // MARK: - Tests

    func testStraightFlightPath() throws {
        var sim = makeSimulation()
        let blueprint = fireboltBlueprint() // gravityFactor=0, speed=256 (1.0 cells/tick)
        let origin = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 10, y: 0)
        _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target)

        // After 1 tick: position ≈ 1 cell
        try sim.advance()
        var snapshot = sim.snapshot
        XCTAssertEqual(snapshot.projectiles.count, 1)
        let p1 = snapshot.projectiles[0]
        XCTAssertEqual(p1.cell.x, 1)
        XCTAssertEqual(p1.cell.y, 0)

        // After 2 ticks: position ≈ 2 cells
        try sim.advance()
        snapshot = sim.snapshot
        let p2 = snapshot.projectiles[0]
        XCTAssertEqual(p2.cell.x, 2)
        XCTAssertEqual(p2.cell.y, 0)

        // After 3 ticks: position ≈ 3 cells
        try sim.advance()
        snapshot = sim.snapshot
        let p3 = snapshot.projectiles[0]
        XCTAssertEqual(p3.cell.x, 3)
        XCTAssertEqual(p3.cell.y, 0)
    }

    func testGravityArc() throws {
        var sim = makeSimulation()
        // lava_lob: gravityFactor=128 (0.5), speed=384 (1.5)
        let blueprint = RecipeRegistry.blueprintById["lava_lob"]!
        let origin = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 10, y: 10)
        _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target)

        // Tick 1: gravity applied, position moves
        try sim.advance()
        var snapshot = sim.snapshot
        XCTAssertEqual(snapshot.projectiles.count, 1)
        let p1 = snapshot.projectiles[0]
        // Initial velocity toward (10,10) at speed 384: vx≈272, vy≈272
        // After gravity: vy = 272 - 128 = 144
        // Position: (1.06, 1.06) → cell (1,1)
        XCTAssertEqual(p1.cell.x, 1)
        XCTAssertEqual(p1.cell.y, 1)

        // Tick 2: gravity applied again
        try sim.advance()
        snapshot = sim.snapshot
        let p2 = snapshot.projectiles[0]
        // vy = 144 - 128 = 16
        // Position accumulates
        XCTAssertGreaterThan(p2.cell.x, p1.cell.x)
        XCTAssertGreaterThanOrEqual(p2.cell.y, p1.cell.y) // y may decrease later

        // Tick 3: gravity applied again, vy becomes negative
        try sim.advance()
        snapshot = sim.snapshot
        let p3 = snapshot.projectiles[0]
        // vy = 16 - 128 = -112 (falling)
        // Projectile should start descending
        XCTAssertGreaterThan(p3.cell.x, p2.cell.x)
    }

    func testSolidCollision() throws {
        var sim = makeSimulation()
        let blueprint = fireboltBlueprint() // gravityFactor=0, speed=256 (1.0 cells/tick)
        let origin = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 10, y: 0)
        _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target)

        // Place solid wall at x=2
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 2, y: 0), material: .solid))

        // Tick 1: wall placed, projectile moves to x=1
        try sim.advance()
        // Tick 2: projectile moves from x=1 to x=2, Bresenham hits wall at x=2
        try sim.advance()

        // Projectile should be removed (impacted)
        let snapshot = sim.snapshot
        XCTAssertEqual(snapshot.projectiles.count, 0)

        // Footprint should be applied at impact cell (2,0) - firebolt has 3x3 footprint
        let material = sim.material(at: CellPosition(x: 2, y: 0))
        XCTAssertEqual(material, .fire)
    }

    func testLiquidPassThrough() throws {
        var sim = makeSimulation()
        // waterjet has .piercing flag, passes through liquids
        let blueprint = waterjetBlueprint() // gravityFactor=0, speed=1024 (4.0 cells/tick), piercing
        let origin = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 10, y: 0)
        _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target)

        // Place water at x=5 (non-blocking)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 5, y: 0), material: .water))

        // Tick 1: water placed, projectile moves
        try sim.advance()
        // Tick 2: projectile moves through water
        try sim.advance()
        let snapshot = sim.snapshot

        // Projectile should continue past the water (piercing)
        XCTAssertEqual(snapshot.projectiles.count, 1)
        let p = snapshot.projectiles[0]
        XCTAssertGreaterThan(p.cell.x, 5)
    }

    func testNoTunnelingThroughThinWall() throws {
        var sim = makeSimulation()
        // High speed: waterjet speed=1024 (4.0 cells/tick)
        let blueprint = waterjetBlueprint()
        let origin = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 10, y: 0)
        _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target)

        // Place a 1-cell-thick solid wall at x=3
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 3, y: 0), material: .solid))

        // Tick 1: wall placed
        try sim.advance()
        // Tick 2: projectile moves from 0 to 4 in one tick (speed 4.0)
        // Bresenham should catch collision at x=3
        try sim.advance()
        let snapshot = sim.snapshot

        // Projectile should be removed (impacted at x=3)
        XCTAssertEqual(snapshot.projectiles.count, 0)
    }

    func testWorldEdgeCollision() throws {
        var sim = makeSimulation()
        let blueprint = fireboltBlueprint()
        // Start at 999,999, target beyond world edge (1,000,001 is out of bounds)
        let origin = CellPosition(x: 999_999, y: 0)
        let target = CellPosition(x: 1_000_010, y: 0)
        _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target)

        // Tick 1: projectile moves to 1,000,000 (still in bounds)
        try sim.advance()
        // Tick 2: projectile moves to 1,000,001 (out of bounds) -> hits world edge
        try sim.advance()
        let snapshot = sim.snapshot

        // Projectile should be removed (impacted at edge)
        XCTAssertEqual(snapshot.projectiles.count, 0)
    }

    func testLifetimeExpiry() throws {
        var sim = makeSimulation()
        // Use a slow projectile with short range
        var blueprint = RecipeRegistry.blueprintById["golden_touch"]! // speed=512
        blueprint.maxRange = 10 // opt-in range; unranged spells fly until impact
        let origin = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 100, y: 0)
        _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target)

        // Lifetime = 10 cells at 2 cells/tick + 1 = 6 ticks; 40 ticks is well past it
        for _ in 0..<40 {
            try sim.advance()
        }
        let snapshot = sim.snapshot

        // Projectile should be removed after lifetime expires
        XCTAssertEqual(snapshot.projectiles.count, 0)
    }

    func testDeterministicReplay() throws {
        // Same seed, same castSpell sequence -> identical snapshot AND identical digest
        func runSequence(seed: UInt64) -> (SimulationSnapshot, UInt64) {
            var sim = Simulation(seed: seed)
            let blueprint = fireboltBlueprint()
            let origin = CellPosition(x: 0, y: 0)
            let target = CellPosition(x: 10, y: 0)
            _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target)
            try! sim.advance()
            try! sim.advance()
            let snapshot = sim.snapshot
            let digest = snapshot.digest
            return (snapshot, digest)
        }

        let (snap1, digest1) = runSequence(seed: 42)
        let (snap2, digest2) = runSequence(seed: 42)

        // Snapshot equality (includes projectiles)
        XCTAssertEqual(snap1, snap2)

        // Digest equality (world-only, same as before)
        XCTAssertEqual(digest1, digest2)
        // Digest version is constant
        XCTAssertEqual(SimulationSnapshot.digestVersion, 24)
    }

    func testCommandBudgetWithProjectiles() throws {
        var sim = makeSimulation()
        let blueprint = fireboltBlueprint()
        let origin = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 10, y: 0)
        _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target)

        // Place solid wall at x=2 for early impact (speed 256 = 1 cell/tick)
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 2, y: 0), material: .solid))

        // Compete 9 explicit spell commands against 150 paint commands.
        for i in 0..<150 {
            try sim.enqueue(SimulationCommand(
                tick: 2, position: CellPosition(x: i, y: 100), material: .solid
            ))
        }
        for i in 0..<9 {
            try sim.enqueue(SimulationCommand(
                tick: 2, position: CellPosition(x: 1_000 + i, y: 100),
                material: .solid, isSpellCommand: true
            ))
        }

        // Tick 1: wall placed, projectile moves to x=1
        try sim.advance()
        // Tick 2: projectile moves to x=2 and hits the wall.
        try sim.advance()

        let material = sim.material(at: CellPosition(x: 2, y: 0))
        XCTAssertEqual(material, .fire)

        for i in 0..<9 {
            XCTAssertEqual(sim.material(at: CellPosition(x: 1_000 + i, y: 100)), .solid)
        }

        var paintCount = 0
        for i in 0..<150 {
            if sim.material(at: CellPosition(x: i, y: 100)) == .solid {
                paintCount += 1
            }
        }
        XCTAssertEqual(paintCount, 139)
    }

    /// Deterministic replay test for firebolt: fixed seed, cast firebolt, verify
    /// projectile positions per tick, and verify impact at expected tick.
    func testFireboltDeterministicReplay() throws {
        // Use a fixed seed for deterministic behavior
        let seed: UInt64 = 42

        // Run 1: place a wall 12 cells out for the firebolt to hit
        var sim1 = Simulation(seed: seed)
        let blueprint1 = RecipeRegistry.blueprintById["firebolt"]!
        let origin = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 12, y: 0) // the wall cell
        _ = sim1.spawnProjectile(blueprint: blueprint1, origin: origin, target: target)

        // Place a solid wall at x=12 to cause impact
        try sim1.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 12, y: 0), material: .solid))

        var positions1: [CellPosition] = []
        for _ in 0..<15 {
            try sim1.advance()
            if let p = sim1.snapshot.projectiles.first {
                positions1.append(p.cell)
            } else {
                positions1.append(CellPosition(x: -1, y: -1)) // marker for "expired"
                break
            }
        }
        let finalSnapshot1 = sim1.snapshot

        // Run 2 (same seed, same operations)
        var sim2 = Simulation(seed: seed)
        let blueprint2 = RecipeRegistry.blueprintById["firebolt"]!
        _ = sim2.spawnProjectile(blueprint: blueprint2, origin: origin, target: target)
        try sim2.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 12, y: 0), material: .solid))

        var positions2: [CellPosition] = []
        for _ in 0..<15 {
            try sim2.advance()
            if let p = sim2.snapshot.projectiles.first {
                positions2.append(p.cell)
            } else {
                positions2.append(CellPosition(x: -1, y: -1))
                break
            }
        }
        let finalSnapshot2 = sim2.snapshot

        // Verify identical projectile positions each tick
        XCTAssertEqual(positions1, positions2, "Projectile positions must be identical across runs with same seed")
        XCTAssertEqual(finalSnapshot1.digest, finalSnapshot2.digest, "Final state must be identical across runs with same seed")

        // With speed=256 (1 cell/tick), wall at x=12:
        // Tick 1-11: positions (1,0) through (11,0)
        // Tick 12: moves to (12,0), hits wall, projectile removed
        // Snapshot after tick 12 shows no projectile
        let expectedPositions = (1...11).map { CellPosition(x: $0, y: 0) }
        XCTAssertEqual(Array(positions1.prefix(11)), expectedPositions, "Firebolt should travel 1 cell per tick for 11 ticks before impact")

        // After 11 recorded positions, 12th advance causes impact and removal
        XCTAssertEqual(positions1.count, 12, "11 position records + 1 expiry marker")
        XCTAssertEqual(finalSnapshot1.projectiles.count, 0, "Projectile should be removed after impact")

        // Verify footprint was applied at impact cell (12,0) - 3x3 fire footprint
        let impactMaterial = sim1.material(at: CellPosition(x: 12, y: 0))
        XCTAssertEqual(impactMaterial, .fire, "Fire footprint should be at impact cell")
    }

    /// Test ranged firebolt expiry (no collision, expires after flying maxRange cells)
    func testFireboltLifetimeExpiry() throws {
        var sim = Simulation(seed: 123)
        var blueprint = RecipeRegistry.blueprintById["firebolt"]!
        blueprint.maxRange = 12 // opt-in range; firebolt itself has none
        let origin = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 100, y: 0) // far target, no walls
        _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target)

        // Firebolt with maxRange=12, speed=256 (1 cell/tick), lifetime=13 ticks
        // Range clamp at maxRange=12 cells stops projectile at ~12 cells (tick 12)
        var positions: [CellPosition] = []
        for _ in 0..<50 {
            try sim.advance()
            if let p = sim.snapshot.projectiles.first {
                positions.append(p.cell)
            } else {
                break
            }
        }

        // Should record ~12 positions (distanceTraveled reaches maxRange=12 at tick ~12)
        XCTAssertEqual(positions.count, 12, "Projectile should record 12 positions before range expiry")
        XCTAssertEqual(positions.last?.x, 12, "Last recorded position should be x=12")
        XCTAssertEqual(sim.snapshot.projectiles.count, 0, "Projectile should be removed after range expiry")
    }

    // MARK: - Bounce Tests

    /// Test bounce flag: projectile reflects off solid walls and continues.
    func testBounceOffVerticalWall() throws {
        var sim = Simulation(seed: 1)
        var blueprint = RecipeRegistry.blueprintById["firebolt"]!
        blueprint = ProjectileBlueprint(
            id: blueprint.id,
            name: blueprint.name,
            primaryMaterial: blueprint.primaryMaterial,
            secondaryMaterial: blueprint.secondaryMaterial,
            maxRange: 32,
            budgetPerTick: blueprint.budgetPerTick,
            cooldownTicks: blueprint.cooldownTicks,
            manaCost: blueprint.manaCost,
            flags: blueprint.flags.union(.bounce),
            footprint: blueprint.footprint,
            gravityFactor: blueprint.gravityFactor,
            speed: blueprint.speed,
            damageType: blueprint.damageType,
            damageBonus: blueprint.damageBonus
        )

        let origin = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 10, y: 0)
        _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target)

        // Place solid wall at x=3 BEFORE spawning
        sim.set(.solid, at: CellPosition(x: 3, y: 0))

        // Tick 1: projectile moves to x=1
        try sim.advance()
        // Tick 2: projectile moves to x=2
        try sim.advance()
        XCTAssertEqual(sim.snapshot.projectiles.count, 1)
        XCTAssertEqual(sim.snapshot.projectiles[0].cell.x, 2)

        // Tick 3: projectile hits wall at x=3, bounces back
        try sim.advance()
        // After bounce, velocity is reflected (flipped x), position clamped to impact cell (3,0)
        // Next tick it moves back toward origin
        XCTAssertEqual(sim.snapshot.projectiles.count, 1)
        XCTAssertEqual(sim.snapshot.projectiles[0].cell.x, 3)

        // Tick 4: projectile moves back to x=2
        try sim.advance()
        XCTAssertEqual(sim.snapshot.projectiles[0].cell.x, 2)

        // Tick 5: projectile moves back to x=1
        try sim.advance()
        XCTAssertEqual(sim.snapshot.projectiles[0].cell.x, 1)

        // Tick 6: projectile moves back to x=0
        try sim.advance()
        XCTAssertEqual(sim.snapshot.projectiles[0].cell.x, 0)
    }

    /// Test bounce off horizontal wall/floor (y-axis reflection)
    func testBounceOffFloor() throws {
        var sim = Simulation(seed: 2)
        var blueprint = RecipeRegistry.blueprintById["firebolt"]!
        blueprint = ProjectileBlueprint(
            id: blueprint.id,
            name: blueprint.name,
            primaryMaterial: blueprint.primaryMaterial,
            secondaryMaterial: blueprint.secondaryMaterial,
            maxRange: 32,
            budgetPerTick: blueprint.budgetPerTick,
            cooldownTicks: blueprint.cooldownTicks,
            manaCost: blueprint.manaCost,
            flags: blueprint.flags.union(.bounce),
            footprint: blueprint.footprint,
            gravityFactor: blueprint.gravityFactor,
            speed: blueprint.speed,
            damageType: blueprint.damageType,
            damageBonus: blueprint.damageBonus
        )

        // Shoot downward toward floor at y=-3
        // Use target y=-1 for exact velocity (-256 Q8 = 1 cell/tick)
        let origin = CellPosition(x: 5, y: 0)
        let target = CellPosition(x: 5, y: -1)
        _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target)

        // Place solid floor at y=-3
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 5, y: -3), material: .solid))

        // Tick 1: floor placed, projectile moves to y=-1
        try sim.advance()
        // Tick 2: projectile moves to y=-2
        try sim.advance()
        // Tick 3: projectile hits floor at y=-3, bounces up
        try sim.advance()
        XCTAssertEqual(sim.snapshot.projectiles[0].cell.y, -3)

        // Tick 4: projectile bounces up to y=-2
        try sim.advance()
        XCTAssertEqual(sim.snapshot.projectiles[0].cell.y, -2)

        // Tick 5: projectile moves up to y=-1
        try sim.advance()
        XCTAssertEqual(sim.snapshot.projectiles[0].cell.y, -1)

        // Tick 6: projectile moves up to y=0
        try sim.advance()
        XCTAssertEqual(sim.snapshot.projectiles[0].cell.y, 0)
    }

    /// Test bounce off corner (both x and y reflected)
    func testBounceOffCorner() throws {
        var sim = Simulation(seed: 3)
        var blueprint = RecipeRegistry.blueprintById["firebolt"]!
        blueprint = ProjectileBlueprint(
            id: blueprint.id,
            name: blueprint.name,
            primaryMaterial: blueprint.primaryMaterial,
            secondaryMaterial: blueprint.secondaryMaterial,
            maxRange: 32,
            budgetPerTick: blueprint.budgetPerTick,
            cooldownTicks: blueprint.cooldownTicks,
            manaCost: blueprint.manaCost,
            flags: blueprint.flags.union(.bounce),
            footprint: blueprint.footprint,
            gravityFactor: blueprint.gravityFactor,
            speed: blueprint.speed,
            damageType: blueprint.damageType,
            damageBonus: blueprint.damageBonus
        )

        // Shoot diagonally toward corner at (3,3)
        let origin = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 5, y: 5)
        _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target)

        // Place solid at (3,3) corner BEFORE spawning
        sim.set(.solid, at: CellPosition(x: 3, y: 3))

        // Tick 1: moves to (1,1)
        try sim.advance()
        // Tick 2: moves to (2,2)
        try sim.advance()
        // Tick 3: moves to (3,3), hits corner, both axes reflected
        try sim.advance()
        XCTAssertEqual(sim.snapshot.projectiles[0].cell, CellPosition(x: 3, y: 3))

        // Tick 4: moves back to (2,2)
        try sim.advance()
        XCTAssertEqual(sim.snapshot.projectiles[0].cell, CellPosition(x: 2, y: 2))

        // Tick 5: moves back to (1,1)
        try sim.advance()
        XCTAssertEqual(sim.snapshot.projectiles[0].cell, CellPosition(x: 1, y: 1))
    }

    /// Test bounce does NOT set hasImpacted - projectile continues
    func testBounceContinuesWithoutImpact() throws {
        var sim = Simulation(seed: 4)
        var blueprint = RecipeRegistry.blueprintById["firebolt"]!
        blueprint = ProjectileBlueprint(
            id: blueprint.id,
            name: blueprint.name,
            primaryMaterial: blueprint.primaryMaterial,
            secondaryMaterial: blueprint.secondaryMaterial,
            maxRange: 32,
            budgetPerTick: blueprint.budgetPerTick,
            cooldownTicks: blueprint.cooldownTicks,
            manaCost: blueprint.manaCost,
            flags: blueprint.flags.union(.bounce),
            footprint: blueprint.footprint,
            gravityFactor: blueprint.gravityFactor,
            speed: blueprint.speed,
            damageType: blueprint.damageType,
            damageBonus: blueprint.damageBonus
        )

        let origin = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 10, y: 0)
        _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target)

        // Place wall at x=2
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 2, y: 0), material: .solid))

        // Tick 1: wall placed, projectile moves to x=1
        try sim.advance()
        // Tick 2: projectile moves to x=2, hits wall, bounces
        try sim.advance()
        // Projectile still active (not removed)
        XCTAssertEqual(sim.snapshot.projectiles.count, 1)
        // Position at wall
        XCTAssertEqual(sim.snapshot.projectiles[0].cell.x, 2)

        // Tick 3: bounces back to x=1
        try sim.advance()
        XCTAssertEqual(sim.snapshot.projectiles[0].cell.x, 1)

        // Tick 4: back to x=0
        try sim.advance()
        XCTAssertEqual(sim.snapshot.projectiles[0].cell.x, 0)

        // Should still be active after many ticks
        for _ in 0..<10 {
            try sim.advance()
        }
        XCTAssertEqual(sim.snapshot.projectiles.count, 1)
    }

    /// Test bounce at world edge: no bounce, stops at edge
    func testBounceAtWorldEdgeStops() throws {
        var sim = Simulation(seed: 5)
        var blueprint = RecipeRegistry.blueprintById["firebolt"]!
        blueprint = ProjectileBlueprint(
            id: blueprint.id,
            name: blueprint.name,
            primaryMaterial: blueprint.primaryMaterial,
            secondaryMaterial: blueprint.secondaryMaterial,
            maxRange: 32,
            budgetPerTick: blueprint.budgetPerTick,
            cooldownTicks: blueprint.cooldownTicks,
            manaCost: blueprint.manaCost,
            flags: blueprint.flags.union(.bounce),
            footprint: blueprint.footprint,
            gravityFactor: blueprint.gravityFactor,
            speed: blueprint.speed,
            damageType: blueprint.damageType,
            damageBonus: blueprint.damageBonus
        )

        // Start at world edge, target beyond
        let origin = CellPosition(x: 999_999, y: 0)
        let target = CellPosition(x: 1_000_010, y: 0)
        _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target)

        // Tick 1: moves to 1,000,000 (in bounds)
        try sim.advance()
        // Tick 2: attempts to move to 1,000,001 (out of bounds) - world edge impact
        try sim.advance()
        // Should be removed, no bounce at world edge
        XCTAssertEqual(sim.snapshot.projectiles.count, 0)
    }

    // MARK: - Friendly Fire Tests

    /// Test friendlyFire OFF: projectile passes through owner's body cells
    func testFriendlyFireOffPassesThroughOwner() throws {
        var sim = Simulation(seed: 10)
        let blueprint = RecipeRegistry.blueprintById["firebolt"]! // no friendlyFire flag

        let origin = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 10, y: 0)
        _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target, owner: .player)

        // Simulate owner body at x=5
        sim.ownerBody = CellRect(minX: 5, minY: 0, maxX: 5, maxY: 0)

        // Tick 1: projectile moves to x=1
        try sim.advance()
        // Tick 2: projectile moves through x=2...4
        try sim.advance()
        try sim.advance()
        try sim.advance()
        // Tick 5: projectile at x=5 (owner body) - should pass through
        try sim.advance()
        XCTAssertEqual(sim.snapshot.projectiles.count, 1)
        XCTAssertEqual(sim.snapshot.projectiles[0].cell.x, 5)

        // Tick 6: projectile continues to x=6
        try sim.advance()
        XCTAssertEqual(sim.snapshot.projectiles[0].cell.x, 6)
    }

    /// Test friendlyFire ON: projectile stops at owner's body cells
    func testFriendlyFireOnStopsAtOwner() throws {
        var sim = Simulation(seed: 11)
        var blueprint = RecipeRegistry.blueprintById["firebolt"]!
        blueprint = ProjectileBlueprint(
            id: blueprint.id,
            name: blueprint.name,
            primaryMaterial: blueprint.primaryMaterial,
            secondaryMaterial: blueprint.secondaryMaterial,
            maxRange: 32,
            budgetPerTick: blueprint.budgetPerTick,
            cooldownTicks: blueprint.cooldownTicks,
            manaCost: blueprint.manaCost,
            flags: blueprint.flags.union(.friendlyFire),
            footprint: blueprint.footprint,
            gravityFactor: blueprint.gravityFactor,
            speed: blueprint.speed,
            damageType: blueprint.damageType,
            damageBonus: blueprint.damageBonus
        )

        let origin = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 10, y: 0)
        _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target, owner: .player)

        // Simulate owner body at x=5
        sim.ownerBody = CellRect(minX: 5, minY: 0, maxX: 5, maxY: 0)

        // Tick 1-4: projectile moves toward owner
        try sim.advance()
        try sim.advance()
        try sim.advance()
        try sim.advance()
        // Tick 5: projectile reaches x=5 (owner body) - should IMPACT
        try sim.advance()
        // Projectile removed, footprint applied
        XCTAssertEqual(sim.snapshot.projectiles.count, 0)
        // Fire footprint at impact cell
        XCTAssertEqual(sim.material(at: CellPosition(x: 5, y: 0)), .fire)
    }

    /// Test friendlyFire applies to non-piercing projectiles too (non-empty materials)
    func testFriendlyFireNonPiercingStopsAtOwnerBody() throws {
        var sim = Simulation(seed: 12)
        let blueprint = RecipeRegistry.blueprintById["firebolt"]!
        var bp = blueprint
        bp = ProjectileBlueprint(
            id: bp.id,
            name: bp.name,
            primaryMaterial: bp.primaryMaterial,
            secondaryMaterial: bp.secondaryMaterial,
            maxRange: bp.maxRange,
            budgetPerTick: bp.budgetPerTick,
            cooldownTicks: bp.cooldownTicks,
            manaCost: bp.manaCost,
            flags: bp.flags.union(.friendlyFire), // friendlyFire ON
            footprint: bp.footprint,
            gravityFactor: bp.gravityFactor,
            speed: bp.speed,
            damageType: bp.damageType,
            damageBonus: bp.damageBonus
        )

        let origin = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 10, y: 0)
        _ = sim.spawnProjectile(blueprint: bp, origin: origin, target: target, owner: .player)

        // Owner body cell
        sim.ownerBody = CellRect(minX: 4, minY: 0, maxX: 4, maxY: 0)

        // Projectile should stop at owner body (blocksCharacter = true for character cells)
        try sim.advance() // tick 1: x=1
        try sim.advance() // tick 2: x=2
        try sim.advance() // tick 3: x=3
        try sim.advance() // tick 4: x=4 - hits owner body, impacts
        XCTAssertEqual(sim.snapshot.projectiles.count, 0)
        XCTAssertEqual(sim.material(at: CellPosition(x: 4, y: 0)), .fire)
    }

    /// Test friendlyFire OFF with non-piercing: passes through owner body
    func testFriendlyFireOffNonPiercingPassesThroughOwner() throws {
        var sim = Simulation(seed: 13)
        let blueprint = RecipeRegistry.blueprintById["firebolt"]! // no friendlyFire

        let origin = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 10, y: 0)
        _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target, owner: .player)

        // Owner body cell
        sim.ownerBody = CellRect(minX: 4, minY: 0, maxX: 4, maxY: 0)

        // Projectile should pass through owner body
        try sim.advance() // tick 1: x=1
        try sim.advance() // tick 2: x=2
        try sim.advance() // tick 3: x=3
        try sim.advance() // tick 4: x=4 - passes through
        XCTAssertEqual(sim.snapshot.projectiles.count, 1)
        XCTAssertEqual(sim.snapshot.projectiles[0].cell.x, 4)

        // Continues past
        try sim.advance() // tick 5: x=5
        XCTAssertEqual(sim.snapshot.projectiles[0].cell.x, 5)
    }

    /// A world-owned shot: friendlyFire flag has no effect
    func testWorldOwnedShotIgnoresFriendlyFire() throws {
        var sim = Simulation(seed: 14)
        var blueprint = RecipeRegistry.blueprintById["firebolt"]!
        blueprint = ProjectileBlueprint(
            id: blueprint.id,
            name: blueprint.name,
            primaryMaterial: blueprint.primaryMaterial,
            secondaryMaterial: blueprint.secondaryMaterial,
            maxRange: 32,
            budgetPerTick: blueprint.budgetPerTick,
            cooldownTicks: blueprint.cooldownTicks,
            manaCost: blueprint.manaCost,
            flags: blueprint.flags.union(.friendlyFire),
            footprint: blueprint.footprint,
            gravityFactor: blueprint.gravityFactor,
            speed: blueprint.speed,
            damageType: blueprint.damageType,
            damageBonus: blueprint.damageBonus
        )

        let origin = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 10, y: 0)
        // World-owned (the default)
        _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target, owner: .world)

        // Body cell set, but a world shot has no owner body
        sim.ownerBody = CellRect(minX: 5, minY: 0, maxX: 5, maxY: 0)

        // Should pass through (no owner to be friendly to)
        try sim.advance()
        try sim.advance()
        try sim.advance()
        try sim.advance()
        try sim.advance() // x=5
        XCTAssertEqual(sim.snapshot.projectiles.count, 1)
        XCTAssertEqual(sim.snapshot.projectiles[0].cell.x, 5)
    }

    // MARK: - Deterministic Replay Tests

    /// Test deterministic replay with bounce
    func testBounceDeterministicReplay() throws {
        func runBounce(seed: UInt64) -> [CellPosition] {
            var sim = Simulation(seed: seed)
            var blueprint = RecipeRegistry.blueprintById["firebolt"]!
            blueprint = ProjectileBlueprint(
                id: blueprint.id,
                name: blueprint.name,
                primaryMaterial: blueprint.primaryMaterial,
                secondaryMaterial: blueprint.secondaryMaterial,
                maxRange: 32,
                budgetPerTick: blueprint.budgetPerTick,
                cooldownTicks: blueprint.cooldownTicks,
                manaCost: blueprint.manaCost,
                flags: blueprint.flags.union(.bounce),
                footprint: blueprint.footprint,
                gravityFactor: blueprint.gravityFactor,
                speed: blueprint.speed,
                damageType: blueprint.damageType,
                damageBonus: blueprint.damageBonus
            )
            let origin = CellPosition(x: 0, y: 0)
            let target = CellPosition(x: 10, y: 0)
            _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target)
            try! sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 3, y: 0), material: .solid))

            var positions: [CellPosition] = []
            for _ in 0..<15 {
                try! sim.advance()
                if let p = sim.snapshot.projectiles.first {
                    positions.append(p.cell)
                } else {
                    positions.append(CellPosition(x: -1, y: -1))
                    break
                }
            }
            return positions
        }

        let pos1 = runBounce(seed: 42)
        let pos2 = runBounce(seed: 42)

        XCTAssertEqual(pos1, pos2, "Bounce positions must be identical across runs with same seed")

        // With speed=256 (1 cell/tick), wall at x=3:
        // Tick 1: wall placed
        // Tick 2: x=1
        // Tick 3: x=2
        // Tick 4: hits wall at x=3, bounces (position clamped to 3)
        // Tick 5: x=2 (bouncing back)
        // Tick 6: x=1
        // Tick 7: x=0
        // Tick 8: x=-1 (but world bounds -1 is valid)
        let expected = [
            CellPosition(x: 1, y: 0), // tick 2
            CellPosition(x: 2, y: 0), // tick 3
            CellPosition(x: 3, y: 0), // tick 4 (impact/bounce)
            CellPosition(x: 2, y: 0), // tick 5
            CellPosition(x: 1, y: 0), // tick 6
            CellPosition(x: 0, y: 0), // tick 7
            CellPosition(x: -1, y: 0), // tick 8
            CellPosition(x: -2, y: 0), // tick 9
            CellPosition(x: -3, y: 0), // tick 10
            CellPosition(x: -4, y: 0), // tick 11
            CellPosition(x: -5, y: 0), // tick 12
            CellPosition(x: -6, y: 0), // tick 13
            CellPosition(x: -7, y: 0), // tick 14
        ]
        XCTAssertEqual(Array(pos1.prefix(expected.count)), expected, "Bounce trajectory must match expected")
    }

    /// Test deterministic replay with friendlyFire
    func testFriendlyFireDeterministicReplay() throws {
        func runFriendlyFire(seed: UInt64) -> [CellPosition] {
            var sim = Simulation(seed: seed)
            var blueprint = RecipeRegistry.blueprintById["firebolt"]!
            blueprint = ProjectileBlueprint(
                id: blueprint.id,
                name: blueprint.name,
                primaryMaterial: blueprint.primaryMaterial,
                secondaryMaterial: blueprint.secondaryMaterial,
                maxRange: 32,
                budgetPerTick: blueprint.budgetPerTick,
                cooldownTicks: blueprint.cooldownTicks,
                manaCost: blueprint.manaCost,
                flags: blueprint.flags.union(.friendlyFire),
                footprint: blueprint.footprint,
                gravityFactor: blueprint.gravityFactor,
                speed: blueprint.speed,
                damageType: blueprint.damageType,
                damageBonus: blueprint.damageBonus
            )
            let origin = CellPosition(x: 0, y: 0)
            let target = CellPosition(x: 10, y: 0)
            _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target, owner: .player)
            sim.ownerBody = CellRect(minX: 4, minY: 0, maxX: 4, maxY: 0)

            var positions: [CellPosition] = []
            for _ in 0..<10 {
                try! sim.advance()
                if let p = sim.snapshot.projectiles.first {
                    positions.append(p.cell)
                } else {
                    positions.append(CellPosition(x: -1, y: -1))
                    break
                }
            }
            return positions
        }

        let pos1 = runFriendlyFire(seed: 123)
        let pos2 = runFriendlyFire(seed: 123)

        XCTAssertEqual(pos1, pos2, "FriendlyFire positions must be identical across runs with same seed")

        // With speed=256 (1 cell/tick), owner at x=4:
        // Tick 2: x=1
        // Tick 3: x=2
        // Tick 4: x=3
        // Tick 5: x=4 - impacts owner body
        // Removed after tick 5
        let expected = [
            CellPosition(x: 1, y: 0),
            CellPosition(x: 2, y: 0),
            CellPosition(x: 3, y: 0),
            CellPosition(x: -1, y: -1), // projectile removed after impact at owner body
        ]
        XCTAssertEqual(Array(pos1.prefix(expected.count)), expected, "FriendlyFire trajectory must match expected")
    }

    /// Test that existing projectiles without new flags behave identically (regression)
    func testRegressionNoNewFlagsBehaviorUnchanged() throws {
        // Same as testStraightFlightPath and testSolidCollision but verifying
        // no behavior change for projectiles without bounce/friendlyFire
        var sim = Simulation(seed: 999)
        let blueprint = RecipeRegistry.blueprintById["firebolt"]! // no new flags
        let origin = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 10, y: 0)
        _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target)

        // Place wall at x=3
        try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 3, y: 0), material: .solid))

        try sim.advance() // tick 1
        try sim.advance() // tick 2: x=1
        try sim.advance() // tick 3: x=2
        try sim.advance() // tick 4: hits wall at x=3

        // Should impact and stop (no bounce)
        XCTAssertEqual(sim.snapshot.projectiles.count, 0)
        XCTAssertEqual(sim.material(at: CellPosition(x: 3, y: 0)), .fire)
    }
}
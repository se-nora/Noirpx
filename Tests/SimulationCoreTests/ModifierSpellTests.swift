import WorldTestSupport
import XCTest
@testable import SimulationCore

final class ModifierSpellTests: XCTestCase {

    // MARK: - Double Cast blueprint

    func testDoubleCastBlueprint() {
        let bp = RecipeRegistry.blueprintById["double_cast"]
        XCTAssertNotNil(bp)
        guard let bp = bp else { return }

        XCTAssertEqual(bp.id, "double_cast")
        XCTAssertEqual(bp.name, "Double Cast")
        XCTAssertTrue(bp.flags.contains(.isModifier), "double_cast must have .isModifier flag")
        XCTAssertEqual(bp.cooldownTicks, 0)
        XCTAssertEqual(bp.manaCost, 0)
        XCTAssertEqual(bp.footprint.cells.count, 0, "modifier has empty footprint")
    }

    // MARK: - Speed Up blueprint

    func testSpeedUpBlueprint() {
        let bp = RecipeRegistry.blueprintById["speed_up"]
        XCTAssertNotNil(bp)
        guard let bp = bp else { return }

        XCTAssertEqual(bp.id, "speed_up")
        XCTAssertEqual(bp.name, "Speed Up")
        XCTAssertTrue(bp.flags.contains(.isModifier), "speed_up must have .isModifier flag")
        XCTAssertEqual(bp.cooldownTicks, 0)
        XCTAssertEqual(bp.manaCost, 0)
        XCTAssertEqual(bp.footprint.cells.count, 0)
    }

    // MARK: - Heavy Shot blueprint

    func testHeavyShotBlueprint() {
        let bp = RecipeRegistry.blueprintById["heavy_shot"]
        XCTAssertNotNil(bp)
        guard let bp = bp else { return }

        XCTAssertEqual(bp.id, "heavy_shot")
        XCTAssertEqual(bp.name, "Heavy Shot")
        XCTAssertTrue(bp.flags.contains(.isModifier), "heavy_shot must have .isModifier flag")
        XCTAssertEqual(bp.cooldownTicks, 0)
        XCTAssertEqual(bp.manaCost, 0)
        XCTAssertEqual(bp.footprint.cells.count, 0)
    }

    // MARK: - Modifier applies to next non-modifier only

    func testModifierAppliesToNextNonModifierOnly() {
        let doubleCast = Spell(blueprint: RecipeRegistry.blueprintById["double_cast"]!)
        let firebolt = Spell(blueprint: RecipeRegistry.blueprintById["firebolt"]!)
        let iceShard = Spell(blueprint: RecipeRegistry.blueprintById["ice_shard"]!)

        // Wand: [double_cast, firebolt, ice_shard]
        let wand = Wand(slots: [doubleCast, firebolt, iceShard], capacity: 3,
                        castDelayTicks: 0, rechargeTimeTicks: 0,
                        manaMax: 100, manaRegenPerTick: 1)
        var controller = WandController(wand: wand, manaPool: ManaPool(maximum: 100, regenerationPerTick: 1, startingMana: 100))

        _ = controller.tryStartCast()

        // Tick 1: double_cast fires (modifier, queued), no spawn
        var pending = controller.tick()
        XCTAssertEqual(pending.count, 0)

        // Tick 2: firebolt fires with double_cast applied -> 2 projectiles
        pending = controller.tick()
        XCTAssertEqual(pending.count, 2)
        XCTAssertTrue(pending.allSatisfy { $0.blueprint.id == "firebolt" })

        // Tick 3: ice_shard fires (no modifier left in queue) -> 1 projectile
        pending = controller.tick()
        XCTAssertEqual(pending.count, 1)
        XCTAssertEqual(pending[0].blueprint.id, "ice_shard")
    }

    // MARK: - Modifier chaining deterministic

    func testModifierChainingDeterministic() {
        let doubleCast = Spell(blueprint: RecipeRegistry.blueprintById["double_cast"]!)
        let firebolt = Spell(blueprint: RecipeRegistry.blueprintById["firebolt"]!)
        let iceShard = Spell(blueprint: RecipeRegistry.blueprintById["ice_shard"]!)

        let wand = Wand(slots: [doubleCast, firebolt, iceShard], capacity: 3,
                        castDelayTicks: 0, rechargeTimeTicks: 0,
                        manaMax: 100, manaRegenPerTick: 1)
        var controller = WandController(wand: wand, manaPool: ManaPool(maximum: 100, regenerationPerTick: 1, startingMana: 100))

        _ = controller.tryStartCast()

        var results: [[WandController.PendingCast]] = []
        for _ in 0..<3 {
            results.append(controller.tick())
        }

        // Replay
        let wand2 = Wand(slots: [doubleCast, firebolt, iceShard], capacity: 3,
                         castDelayTicks: 0, rechargeTimeTicks: 0,
                         manaMax: 100, manaRegenPerTick: 1)
        var controller2 = WandController(wand: wand2, manaPool: ManaPool(maximum: 100, regenerationPerTick: 1, startingMana: 100))

        _ = controller2.tryStartCast()

        var results2: [[WandController.PendingCast]] = []
        for _ in 0..<3 {
            results2.append(controller2.tick())
        }

        // Compare
        XCTAssertEqual(results.count, results2.count)
        for (run1, run2) in zip(results, results2) {
            XCTAssertEqual(run1.count, run2.count)
            for (p1, p2) in zip(run1, run2) {
                XCTAssertEqual(p1.blueprint.id, p2.blueprint.id)
                XCTAssertEqual(p1.slotIndex, p2.slotIndex)
            }
        }
    }

    // MARK: - Modifier recipes match after base recipes

    func testModifierRecipesMatchAfterBaseRecipes() {
        let registry = RecipeRegistry.standard

        // Base recipes = 10 (firebolt through magic_missile)
        // Plus bomb and dig_bolt = 12 base-like, then 10 modifiers (double_cast, speed_up, heavy_shot, damage_plus, multicast, divide_by, trigger, timer, death, draw_many), then dig_bolt
        let baseCount = 10
        XCTAssertEqual(registry.recipes.count, 22)

        // Modifier recipes are at indices 11 through 20 (after 10 base + bomb inserted before gunpowder_blast)
        let modifierIds = ["double_cast", "speed_up", "heavy_shot", "damage_plus", "multicast", "divide_by",
                           "trigger", "timer", "death", "draw_many"]
        for (index, id) in modifierIds.enumerated() {
            let recipe = registry.recipes[baseCount + 1 + index] // +1 for bomb inserted before gunpowder_blast
            XCTAssertEqual(recipe.id, id)
            XCTAssertTrue(recipe.output.flags.contains(.isModifier), "\(id) must have .isModifier flag")
        }

        // Crafting grid matching modifier patterns should find them
        var doubleCastGrid = CraftingGrid()
        _ = doubleCastGrid.setSlot(0, material: .magicLiquid, count: 1)
        _ = doubleCastGrid.setSlot(1, material: .magicLiquid, count: 1)
        _ = doubleCastGrid.setSlot(4, material: .magicLiquid, count: 1)
        let dcMatch = registry.match(doubleCastGrid)
        XCTAssertNotNil(dcMatch)
        XCTAssertEqual(dcMatch?.id, "double_cast")

        var speedUpGrid = CraftingGrid()
        _ = speedUpGrid.setSlot(0, material: .magicLiquid, count: 1)
        _ = speedUpGrid.setSlot(2, material: .magicLiquid, count: 1)
        _ = speedUpGrid.setSlot(4, material: .magicLiquid, count: 1)
        let suMatch = registry.match(speedUpGrid)
        XCTAssertNotNil(suMatch)
        XCTAssertEqual(suMatch?.id, "speed_up")

        var heavyShotGrid = CraftingGrid()
        _ = heavyShotGrid.setSlot(1, material: .magicLiquid, count: 1)
        _ = heavyShotGrid.setSlot(2, material: .magicLiquid, count: 1)
        _ = heavyShotGrid.setSlot(4, material: .magicLiquid, count: 1)
        let hsMatch = registry.match(heavyShotGrid)
        XCTAssertNotNil(hsMatch)
        XCTAssertEqual(hsMatch?.id, "heavy_shot")

        // damage_plus: [.magicLiquid, nil, nil, nil, .magicLiquid, ...]
        var damagePlusGrid = CraftingGrid()
        _ = damagePlusGrid.setSlot(0, material: .magicLiquid, count: 1)
        _ = damagePlusGrid.setSlot(4, material: .magicLiquid, count: 1)
        let dpMatch = registry.match(damagePlusGrid)
        XCTAssertNotNil(dpMatch)
        XCTAssertEqual(dpMatch?.id, "damage_plus")

        // trigger / timer / death: magicLiquid over gunpowder / sand / blood
        for (material, id) in [(Material.gunpowder, "trigger"), (.sand, "timer"), (.blood, "death")] {
            var payloadGrid = CraftingGrid()
            _ = payloadGrid.setSlot(0, material: .magicLiquid, count: 1)
            _ = payloadGrid.setSlot(3, material: material, count: 1)
            XCTAssertEqual(registry.match(payloadGrid)?.id, id)
        }
    }

    // MARK: - SpeedUp and HeavyShot are stubs (no gameplay effect this slice)

    func testSpeedUpAndHeavyShotApplyStatModifiers() {
        let originalFireboltBp = RecipeRegistry.blueprintById["firebolt"]!

        // speed_up: doubles speed, reduces a set maxRange by 2 (min 1); no range stays none
        var controller = WandController()
        let speedUpBp = controller.applyModifierForTest(RecipeRegistry.blueprintById["speed_up"]!, to: [originalFireboltBp])[0]
        XCTAssertEqual(speedUpBp.speed, originalFireboltBp.speed * 2, "speed_up doubles speed")
        XCTAssertNil(speedUpBp.maxRange, "speed_up does not give an unranged spell a range")
        var rangedFirebolt = originalFireboltBp
        rangedFirebolt.maxRange = 2
        let rangedSpeedUpBp = controller.applyModifierForTest(RecipeRegistry.blueprintById["speed_up"]!, to: [rangedFirebolt])[0]
        XCTAssertEqual(rangedSpeedUpBp.maxRange, 1, "speed_up reduces a set maxRange by 2 (min 1)")
        XCTAssertEqual(speedUpBp.damageBonus, 0, "speed_up does not change damageBonus")
        XCTAssertEqual(speedUpBp.recoil, 0, "speed_up does not change recoil")

        // heavy_shot: damageBonus += 10, speed = max(1, speed * 3 / 4), recoil += 8
        let heavyShotBp = controller.applyModifierForTest(RecipeRegistry.blueprintById["heavy_shot"]!, to: [originalFireboltBp])[0]
        XCTAssertEqual(heavyShotBp.damageBonus, 10, "heavy_shot adds +10 damageBonus")
        XCTAssertEqual(heavyShotBp.speed, ProjectileSpeed(max(1, Int(originalFireboltBp.speed) * 3 / 4)), "heavy_shot reduces speed to 3/4")
        XCTAssertEqual(heavyShotBp.recoil, 8, "heavy_shot adds +8 recoil")
        XCTAssertEqual(heavyShotBp.maxRange, originalFireboltBp.maxRange, "heavy_shot does not change maxRange")
    }

    func testDamagePlusAppliesStatModifier() {
        let fireboltBp = RecipeRegistry.blueprintById["firebolt"]!
        var controller = WandController()
        let damagePlusBp = controller.applyModifierForTest(RecipeRegistry.blueprintById["damage_plus"]!, to: [fireboltBp])[0]
        XCTAssertEqual(damagePlusBp.damageBonus, 5, "damage_plus adds +5 damageBonus")
        XCTAssertEqual(damagePlusBp.speed, fireboltBp.speed, "damage_plus does not change speed")
        XCTAssertEqual(damagePlusBp.recoil, 0, "damage_plus does not change recoil")
    }

    func testModifiersChainCorrectly() {
        // speed_up then heavy_shot then damage_plus on firebolt
        let baseBp = RecipeRegistry.blueprintById["firebolt"]!
        var controller = WandController()
        var bp = controller.applyModifierForTest(RecipeRegistry.blueprintById["speed_up"]!, to: [baseBp])[0]
        bp = controller.applyModifierForTest(RecipeRegistry.blueprintById["heavy_shot"]!, to: [bp])[0]
        bp = controller.applyModifierForTest(RecipeRegistry.blueprintById["damage_plus"]!, to: [bp])[0]

        XCTAssertEqual(bp.speed, ProjectileSpeed(max(1, Int(baseBp.speed * 2) * 3 / 4)), "chained speed: double then 3/4")
        XCTAssertEqual(bp.damageBonus, 15, "chained damageBonus: 10 + 5")
        XCTAssertEqual(bp.recoil, 8, "chained recoil: 8")
        XCTAssertNil(bp.maxRange, "chained modifiers keep an unranged spell unranged")
    }

    func testDoubleCastStillDuplicatesBlueprint() {
        // Regression: double_cast still duplicates the carrier blueprint
        let fireboltBp = RecipeRegistry.blueprintById["firebolt"]!
        var controller = WandController()
        let results = controller.applyModifierForTest(RecipeRegistry.blueprintById["double_cast"]!, to: [fireboltBp])
        XCTAssertEqual(results.count, 2, "double_cast duplicates blueprint")
        XCTAssertEqual(results[0].id, "firebolt")
        XCTAssertEqual(results[1].id, "firebolt")
    }

    // MARK: - DamageBonus plumbing (spawn → entity → creature damage)

    func testDamageBonusPlumbingThroughCreatureDamage() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let spawn = base.world.spawn
        let crawler = Creature(id: 1, kind: .crawler, position: spawn)

        var run = CaveRun(
            seed: base.seed, size: base.size, world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                               y: base.world.spawn.y - 200)),
            outcome: .playing, simulation: base.simulation, fallLimit: base.fallLimit,
            creatures: [crawler], nextCreatureId: 2
        )

        // Inject projectile path hitting creature with damageBonus = 10 (heavy_shot)
        run.testInjectDamage(
            projectilePaths: [(projectileId: 1,
                               cells: [spawn, CellPosition(x: spawn.x + 1, y: spawn.y)],
                               damageType: .physical,
                               damageBonus: 10, owner: .player)],
            explosions: []
        )
        run.advanceCreatures()

        // Crawler projectileDamage = 1, damageBonus = 10, 1 hit → damage = (1+10)*1 = 11
        // Crawler maxHealth = 3 → dead
        XCTAssertFalse(run.creatures[0].alive, "Creature should be dead from heavy_shot damage")
        XCTAssertEqual(run.creatures[0].health, 0)
    }

    func testDamagePlusPlumbingThroughCreatureDamage() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let spawn = base.world.spawn
        let crawler = Creature(id: 1, kind: .crawler, position: spawn)

        var run = CaveRun(
            seed: base.seed, size: base.size, world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                               y: base.world.spawn.y - 200)),
            outcome: .playing, simulation: base.simulation, fallLimit: base.fallLimit,
            creatures: [crawler], nextCreatureId: 2
        )

        // Inject projectile path hitting creature with damageBonus = 5 (damage_plus)
        run.testInjectDamage(
            projectilePaths: [(projectileId: 1,
                               cells: [spawn, CellPosition(x: spawn.x + 1, y: spawn.y)],
                               damageType: .physical,
                               damageBonus: 5, owner: .player)],
            explosions: []
        )
        run.advanceCreatures()

        // Crawler projectileDamage = 1, damageBonus = 5, 1 hit → damage = (1+5)*1 = 6
        // Crawler maxHealth = 3 → dead
        XCTAssertFalse(run.creatures[0].alive, "Creature should be dead from damage_plus damage")
        XCTAssertEqual(run.creatures[0].health, 0)
    }

    func testDamageBonusDoesNotApplyWhenNoProjectileHits() throws {
        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let spawn = base.world.spawn
        let crawler = Creature(id: 1, kind: .crawler, position: spawn)

        var run = CaveRun(
            seed: base.seed, size: base.size, world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                               y: base.world.spawn.y - 200)),
            outcome: .playing, simulation: base.simulation, fallLimit: base.fallLimit,
            creatures: [crawler], nextCreatureId: 2
        )

        // Inject projectile path far from creature → no hit
        run.testInjectDamage(
            projectilePaths: [(projectileId: 1,
                               cells: [CellPosition(x: spawn.x + 100, y: spawn.y)],
                               damageType: .physical,
                               damageBonus: 100, owner: .player)],
            explosions: []
        )
        run.advanceCreatures()

        XCTAssertTrue(run.creatures[0].alive, "Creature should be alive since projectile missed")
        XCTAssertEqual(run.creatures[0].health, crawler.maxHealth)
    }

    // MARK: - Deterministic replay with stat modifiers

    func testDeterministicReplayWithStatModifiers() throws {
        // Same seed + same inputs → bit-identical snapshots
        func replay(seed: UInt64) throws -> CaveRun {
            var run = try CaveRun(seed: seed, width: 256, height: 128)
            for tick in 1...60 {
                try run.advance(horizontal: tick <= CaveSpawnTemplate.walkOffSteps ? -1 : 0, jump: false)
            }
            return run
        }

        let first = try replay(seed: DailyWorld.seed)
        let second = try replay(seed: DailyWorld.seed)
        XCTAssertEqual(first.simulation.snapshot, second.simulation.snapshot)
    }

    // MARK: - Criterion 1: speed_up spawned entity velocity/lifetime

    func testSpeedUpSpawnedEntityVelocityAndLifetime() throws {
        // Apply speed_up to firebolt: speed 256→512, still no range
        let baseBp = RecipeRegistry.blueprintById["firebolt"]!
        var controller = WandController()
        let modifiedBp = controller.applyModifierForTest(RecipeRegistry.blueprintById["speed_up"]!, to: [baseBp])[0]

        XCTAssertEqual(modifiedBp.speed, 512, "speed_up doubles speed from 256 to 512")
        XCTAssertNil(modifiedBp.maxRange, "speed_up keeps firebolt unranged")

        // Spawn projectile with modified blueprint
        var sim = Simulation(seed: 1)
        let origin = CellPosition(x: 0, y: 0)
        let target = CellPosition(x: 10, y: 0)
        _ = sim.spawnProjectile(blueprint: modifiedBp, origin: origin, target: target)

        // Advance one tick to populate snapshot
        try sim.advance()
        let snapshot = sim.snapshot
        XCTAssertEqual(snapshot.projectiles.count, 1)
        let proj = snapshot.projectiles[0]

        // Velocity magnitude should be 2 cells/tick (512 Q8 / 256 = 2)
        let vx = proj.velocity.x
        let vy = proj.velocity.y
        let speedQ8 = Int(round(sqrt(Double(vx * vx + vy * vy))))
        XCTAssertEqual(speedQ8, 512, "Spawned entity velocity magnitude should be 512 Q8 (2.0 cells/tick)")

        // maxSpeed should be 512
        XCTAssertEqual(proj.maxSpeed, 512)

        // Unranged lifetime cap; after 1 advance() tick it is one lower.
        XCTAssertEqual(Int(proj.lifetimeTicks), ProjectileBlueprint.unrangedLifetimeTicks - 1)
    }

    // MARK: - Criteria 2 & 3: multi-hit damage formula verification

    func testHeavyShotMultiHitDamage() throws {
        // Crawler: projectileDamage=1, maxHealth=3, armor=0 (fleshy)
        // heavy_shot damageBonus = 10
        // Single hit: (1 + 10) * 1 = 11 → dead
        // Two hits: (1 + 10) * 2 = 22 → dead
        // Small bonus 1: (1 + 1) * 1 = 2 → health = 1, alive
        let base = try CaveRun(seed: DailyWorld.seeds[0], width: 256, height: 128)
        let spawn = base.world.spawn
        let crawler = Creature(id: 1, kind: .crawler, position: spawn)

        var run = CaveRun(
            seed: base.seed, size: base.size, world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                               y: base.world.spawn.y - 200)),
            outcome: .playing, simulation: base.simulation, fallLimit: base.fallLimit,
            creatures: [crawler], nextCreatureId: 2
        )

        // Single hit: damage = (1 + 10) * 1 = 11 > maxHealth=3 → dead
        run.testInjectDamage(
            projectilePaths: [(projectileId: 1,
                               cells: [spawn, CellPosition(x: spawn.x + 1, y: spawn.y)],
                               damageType: .physical,
                               damageBonus: 10, owner: .player)],
            explosions: []
        )
        run.advanceCreatures()
        XCTAssertFalse(run.creatures[0].alive, "Crawler should die from single heavy_shot hit")
        XCTAssertEqual(run.creatures[0].health, 0)

        // Multi-hit: two hits with damageBonus=10 each
        let base2 = try CaveRun(seed: DailyWorld.seeds[1], width: 256, height: 128)
        let spawn2 = base2.world.spawn
        let crawler2 = Creature(id: 1, kind: .crawler, position: spawn2)

        var run2 = CaveRun(
            seed: base2.seed, size: base2.size, world: base2.world,
            character: FixtureCharacter(position: CellPosition(x: base2.world.spawn.x + 200,
                                                                y: base2.world.spawn.y - 200)),
            outcome: .playing, simulation: base2.simulation, fallLimit: base2.fallLimit,
            creatures: [crawler2], nextCreatureId: 2
        )

        // Two hits: damage = (1 + 10) * 2 = 22
        run2.testInjectDamage(
            projectilePaths: [
                (projectileId: 1,
                 cells: [spawn2, CellPosition(x: spawn2.x + 1, y: spawn2.y)],
                 damageType: .physical,
                 damageBonus: 10, owner: .player),
                (projectileId: 2,
                 cells: [spawn2, CellPosition(x: spawn2.x + 1, y: spawn2.y)],
                 damageType: .physical,
                 damageBonus: 10, owner: .player),
            ],
            explosions: []
        )
        run2.advanceCreatures()
        XCTAssertFalse(run2.creatures[0].alive, "Crawler should die from two heavy_shot hits")
        XCTAssertEqual(run2.creatures[0].health, 0)

        // Partial damage: crawler with single hit damageBonus=1
        let base3 = try CaveRun(seed: DailyWorld.seeds[2], width: 256, height: 128)
        let spawn3 = base3.world.spawn
        let crawler3 = Creature(id: 1, kind: .crawler, position: spawn3)

        var run3 = CaveRun(
            seed: base3.seed, size: base3.size, world: base3.world,
            character: FixtureCharacter(position: CellPosition(x: base3.world.spawn.x + 200,
                                                                y: base3.world.spawn.y - 200)),
            outcome: .playing, simulation: base3.simulation, fallLimit: base3.fallLimit,
            creatures: [crawler3], nextCreatureId: 2
        )

        // Single hit with damageBonus=1: damage = (1 + 1) * 1 = 2, health = 3 - 2 = 1
        run3.testInjectDamage(
            projectilePaths: [(projectileId: 1,
                               cells: [spawn3, CellPosition(x: spawn3.x + 1, y: spawn3.y)],
                               damageType: .physical,
                               damageBonus: 1, owner: .player)],
            explosions: []
        )
        run3.advanceCreatures()
        XCTAssertTrue(run3.creatures[0].alive, "Crawler should survive small bonus hit")
        XCTAssertEqual(run3.creatures[0].health, 1, "Health after (1+1)*1 = 2 damage: 3-2=1")
    }

    func testDamagePlusMultiHitDamage() throws {
        // Crawler: projectileDamage=1, maxHealth=3, armor=0 (fleshy)
        // damage_plus damageBonus = 5
        // Single hit: (1 + 5) * 1 = 6 → dead
        // Two hits: (1 + 5) * 2 = 12 → dead
        // Small bonus 1: (1 + 1) * 1 = 2 → health = 1, alive
        let base = try CaveRun(seed: DailyWorld.seeds[0], width: 256, height: 128)
        let spawn = base.world.spawn
        let crawler = Creature(id: 1, kind: .crawler, position: spawn)

        var run = CaveRun(
            seed: base.seed, size: base.size, world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                               y: base.world.spawn.y - 200)),
            outcome: .playing, simulation: base.simulation, fallLimit: base.fallLimit,
            creatures: [crawler], nextCreatureId: 2
        )

        // Single hit: damage = (1 + 5) * 1 = 6 > maxHealth=3 → dead
        run.testInjectDamage(
            projectilePaths: [(projectileId: 1,
                               cells: [spawn, CellPosition(x: spawn.x + 1, y: spawn.y)],
                               damageType: .physical,
                               damageBonus: 5, owner: .player)],
            explosions: []
        )
        run.advanceCreatures()
        XCTAssertFalse(run.creatures[0].alive, "Crawler should die from single damage_plus hit")
        XCTAssertEqual(run.creatures[0].health, 0)

        // Multi-hit: two hits with damageBonus=5 each
        let base2 = try CaveRun(seed: DailyWorld.seeds[1], width: 256, height: 128)
        let spawn2 = base2.world.spawn
        let crawler2 = Creature(id: 1, kind: .crawler, position: spawn2)

        var run2 = CaveRun(
            seed: base2.seed, size: base2.size, world: base2.world,
            character: FixtureCharacter(position: CellPosition(x: base2.world.spawn.x + 200,
                                                                y: base2.world.spawn.y - 200)),
            outcome: .playing, simulation: base2.simulation, fallLimit: base2.fallLimit,
            creatures: [crawler2], nextCreatureId: 2
        )

        // Two hits: damage = (1 + 5) * 2 = 12
        run2.testInjectDamage(
            projectilePaths: [
                (projectileId: 1,
                 cells: [spawn2, CellPosition(x: spawn2.x + 1, y: spawn2.y)],
                 damageType: .physical,
                 damageBonus: 5, owner: .player),
                (projectileId: 2,
                 cells: [spawn2, CellPosition(x: spawn2.x + 1, y: spawn2.y)],
                 damageType: .physical,
                 damageBonus: 5, owner: .player),
            ],
            explosions: []
        )
        run2.advanceCreatures()
        XCTAssertFalse(run2.creatures[0].alive)
        XCTAssertEqual(run2.creatures[0].health, 0)

        // Partial damage: single hit damageBonus=1
        let base3 = try CaveRun(seed: DailyWorld.seeds[2], width: 256, height: 128)
        let spawn3 = base3.world.spawn
        let crawler3 = Creature(id: 1, kind: .crawler, position: spawn3)

        var run3 = CaveRun(
            seed: base3.seed, size: base3.size, world: base3.world,
            character: FixtureCharacter(position: CellPosition(x: base3.world.spawn.x + 200,
                                                                y: base3.world.spawn.y - 200)),
            outcome: .playing, simulation: base3.simulation, fallLimit: base3.fallLimit,
            creatures: [crawler3], nextCreatureId: 2
        )

        run3.testInjectDamage(
            projectilePaths: [(projectileId: 1,
                               cells: [spawn3, CellPosition(x: spawn3.x + 1, y: spawn3.y)],
                               damageType: .physical,
                               damageBonus: 1, owner: .player)],
            explosions: []
        )
        run3.advanceCreatures()
        XCTAssertTrue(run3.creatures[0].alive)
        XCTAssertEqual(run3.creatures[0].health, 1, "Health after (1+1)*1 = 2 damage: 3-2=1")
    }

    // MARK: - End-to-end: spawn → advance → creature damage through real path

    func testHeavyShotEndToEndSpawnAdvanceDamage() throws {
        // Apply heavy_shot to firebolt → damageBonus=10
        let baseBp = RecipeRegistry.blueprintById["firebolt"]!
        var controller = WandController()
        let modifiedBp = controller.applyModifierForTest(RecipeRegistry.blueprintById["heavy_shot"]!, to: [baseBp])[0]
        XCTAssertEqual(modifiedBp.damageBonus, 10, "heavy_shot sets damageBonus=10")

        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let spawn = base.world.spawn
        // Crawler 1 cell to the right of spawn
        let crawlerPos = CellPosition(x: spawn.x + 1, y: spawn.y)
        let crawler = Creature(id: 1, kind: .crawler, position: crawlerPos)

        var run = CaveRun(
            seed: base.seed, size: base.size, world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                               y: base.world.spawn.y - 200)),
            outcome: .playing, simulation: base.simulation, fallLimit: base.fallLimit,
            creatures: [crawler], nextCreatureId: 2
        )

        // Spawn firebolt from spawn toward creature 1 cell away.
        // Firebolt speed=256 → 1 cell/tick, so reaches target in 1 tick.
        run.testSpawnProjectile(blueprint: modifiedBp, origin: spawn, target: crawlerPos)

        try run.advance(horizontal: 0, jump: false)

        // Crawler projectileDamage=1, damageBonus=10, 1 hit → damage = (1+10)*1 = 11 > maxHealth=3
        XCTAssertFalse(run.creatures[0].alive, "Crawler should die from heavy_shot end-to-end damage")
        XCTAssertEqual(run.creatures[0].health, 0)
    }

    func testDamagePlusEndToEndSpawnAdvanceDamage() throws {
        // Apply damage_plus to firebolt → damageBonus=5
        let baseBp = RecipeRegistry.blueprintById["firebolt"]!
        var controller = WandController()
        let modifiedBp = controller.applyModifierForTest(RecipeRegistry.blueprintById["damage_plus"]!, to: [baseBp])[0]
        XCTAssertEqual(modifiedBp.damageBonus, 5, "damage_plus sets damageBonus=5")

        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let spawn = base.world.spawn
        let crawlerPos = CellPosition(x: spawn.x + 1, y: spawn.y)
        let crawler = Creature(id: 1, kind: .crawler, position: crawlerPos)

        var run = CaveRun(
            seed: base.seed, size: base.size, world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                               y: base.world.spawn.y - 200)),
            outcome: .playing, simulation: base.simulation, fallLimit: base.fallLimit,
            creatures: [crawler], nextCreatureId: 2
        )

        run.testSpawnProjectile(blueprint: modifiedBp, origin: spawn, target: crawlerPos)

        try run.advance(horizontal: 0, jump: false)

        // Crawler projectileDamage=1, damageBonus=5, 1 hit → damage = (1+5)*1 = 6 > maxHealth=3
        XCTAssertFalse(run.creatures[0].alive, "Crawler should die from damage_plus end-to-end damage")
        XCTAssertEqual(run.creatures[0].health, 0)
    }

    func testUnmodifiedProjectileDamageEndToEndSpawnAdvance() throws {
        // Unmodified firebolt → damageBonus=0
        let baseBp = RecipeRegistry.blueprintById["firebolt"]!
        XCTAssertEqual(baseBp.damageBonus, 0)

        let base = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        let spawn = base.world.spawn
        let crawlerPos = CellPosition(x: spawn.x + 1, y: spawn.y)
        let crawler = Creature(id: 1, kind: .crawler, position: crawlerPos)

        var run = CaveRun(
            seed: base.seed, size: base.size, world: base.world,
            character: FixtureCharacter(position: CellPosition(x: base.world.spawn.x + 200,
                                                               y: base.world.spawn.y - 200)),
            outcome: .playing, simulation: base.simulation, fallLimit: base.fallLimit,
            creatures: [crawler], nextCreatureId: 2
        )

        run.testSpawnProjectile(blueprint: baseBp, origin: spawn, target: crawlerPos)

        try run.advance(horizontal: 0, jump: false)

        // Crawler projectileDamage=1, damageBonus=0, 1 hit → damage = (1+0)*1 = 1
        // Crawler maxHealth=3 → health = 2, alive
        XCTAssertTrue(run.creatures[0].alive, "Crawler should survive unmodified firebolt hit")
        XCTAssertEqual(run.creatures[0].health, 2, "Health after (1+0)*1 = 1 damage: 3-1=2")
    }
}

// MARK: - Multicast Tests

extension ModifierSpellTests {
    func testMulticastReturnsThreeCarriersWithAimOffsets() {
        // multicast returns N=3 copies of the carrier blueprint
        let fireboltBp = RecipeRegistry.blueprintById["firebolt"]!
        var controller = WandController(wand: Wand(), manaPool: ManaPool(), seed: 12345, wandIndex: 0)
        let results = controller.applyModifierForTest(RecipeRegistry.blueprintById["multicast"]!, to: [fireboltBp])

        XCTAssertEqual(results.count, 3, "multicast returns 3 copies of carrier")
        XCTAssertEqual(controller.pendingAimOffsets.count, 3, "multicast produces 3 aim offsets")
        // Base offsets are -2, 0, +2 on x-axis, y is always 0; jitter adds -1, 0, or 1
        let xs = controller.pendingAimOffsets.map { $0.x }.sorted()
        // Each base offset + jitter should fall in specific ranges:
        // i=0: base -2 + jitter [-1,0,1] => [-3, -2, -1]
        // i=1: base  0 + jitter [-1,0,1] => [-1,  0,  1]
        // i=2: base  2 + jitter [-1,0,1] => [ 1,  2,  3]
        XCTAssertTrue(xs[0] >= -3 && xs[0] <= -1, "first offset near -2, got \(xs[0])")
        XCTAssertTrue(xs[1] >= -1 && xs[1] <= 1, "second offset near 0, got \(xs[1])")
        XCTAssertTrue(xs[2] >= 1 && xs[2] <= 3, "third offset near 2, got \(xs[2])")
        XCTAssertEqual(controller.pendingAimOffsets[0].y, 0)
        XCTAssertEqual(controller.pendingAimOffsets[1].y, 0)
        XCTAssertEqual(controller.pendingAimOffsets[2].y, 0)
    }

    func testMulticastDeterministicSameSeedBitIdentical() {
        // Same seed + wandIndex = bit-identical aim offsets
        let fireboltBp = RecipeRegistry.blueprintById["firebolt"]!

        var controller1 = WandController(wand: Wand(), manaPool: ManaPool(), seed: 999, wandIndex: 42)
        let _ = controller1.applyModifierForTest(RecipeRegistry.blueprintById["multicast"]!, to: [fireboltBp])
        let offsets1 = controller1.pendingAimOffsets

        var controller2 = WandController(wand: Wand(), manaPool: ManaPool(), seed: 999, wandIndex: 42)
        let _ = controller2.applyModifierForTest(RecipeRegistry.blueprintById["multicast"]!, to: [fireboltBp])
        let offsets2 = controller2.pendingAimOffsets

        XCTAssertEqual(offsets1.count, 3, "first call produces 3 offsets")
        XCTAssertEqual(offsets2.count, 3, "second call produces 3 offsets")
        XCTAssertEqual(offsets1, offsets2, "same seed produces bit-identical aim offsets")
    }

    func testMulticastDifferentSeedProducesDifferentRNGState() {
        // Different seed = different deterministic RNG state after multicast
        let fireboltBp = RecipeRegistry.blueprintById["firebolt"]!

        var controller1 = WandController(wand: Wand(), manaPool: ManaPool(), seed: 111, wandIndex: 0)
        let _ = controller1.applyModifierForTest(RecipeRegistry.blueprintById["multicast"]!, to: [fireboltBp])

        var controller2 = WandController(wand: Wand(), manaPool: ManaPool(), seed: 222, wandIndex: 0)
        let _ = controller2.applyModifierForTest(RecipeRegistry.blueprintById["multicast"]!, to: [fireboltBp])

        XCTAssertNotEqual(controller1.rng, controller2.rng, "different seeds produce different RNG states")
    }

    func testMulticastRecipeResolvesInRegistry() {
        // multicast recipe exists and has isModifier flag
        let multicastRecipe = RecipeRegistry.standard.recipes.first { $0.id == "multicast" }
        XCTAssertNotNil(multicastRecipe, "multicast recipe should exist in standard registry")
        XCTAssertTrue(multicastRecipe?.output.flags.contains(.isModifier) == true, "multicast should be marked isModifier")
        XCTAssertEqual(multicastRecipe?.output.id, "multicast", "multicast recipe output id")
        XCTAssertEqual(multicastRecipe?.output.manaCost, 0, "multicast mana cost is 0")
        XCTAssertEqual(multicastRecipe?.output.cooldownTicks, 0, "multicast cooldown is 0")
    }

    func testMulticastTickProducesPendingCastsWithOffsets() throws {
        // Integration: tick() on a wand with [multicast, firebolt, nil] produces 3 PendingCasts,
        // all with firebolt blueprint, each with an aimOffset.
        let multicastBp = RecipeRegistry.blueprintById["multicast"]!
        let fireboltBp = RecipeRegistry.blueprintById["firebolt"]!

        var controller = WandController(
            wand: Wand(slots: [Spell(blueprint: multicastBp), Spell(blueprint: fireboltBp), nil], capacity: 3),
            manaPool: ManaPool(),
            seed: 555,
            wandIndex: 7
        )

        let startResult = controller.tryStartCast()
        XCTAssertEqual(startResult, .started, "cast sequence should start")

        // Tick until the carrier fires and modifiers are applied
        var allPending: [WandController.PendingCast] = []
        for _ in 0..<10 {
            allPending.append(contentsOf: controller.tick())
            if !allPending.isEmpty { break }
        }

        let multicastPendings = allPending.filter { $0.blueprint.id == "firebolt" }
        XCTAssertEqual(multicastPendings.count, 3, "multicast produces 3 firebolt pending casts")
        // Each pending should have an aimOffset (may be (0,0) if jitter happens to be 0 for all, but at least distinct)
        let offsets = multicastPendings.map { $0.aimOffset }
        XCTAssertEqual(offsets.count, 3, "3 aim offsets produced")
        // At least one offset should be non-zero (jitter makes them distinct)
        let nonZeroOffsets = offsets.filter { $0.x != 0 || $0.y != 0 }
        XCTAssertTrue(nonZeroOffsets.count > 0, "at least one aim offset should be non-zero with jitter")
    }

    func testMulticastDistinctAimDirections() {
        // multicast produces aim offsets with distinct x values (-2, 0, 2 base + jitter)
        let fireboltBp = RecipeRegistry.blueprintById["firebolt"]!
        var controller = WandController(wand: Wand(), manaPool: ManaPool(), seed: 777, wandIndex: 3)
        let _ = controller.applyModifierForTest(RecipeRegistry.blueprintById["multicast"]!, to: [fireboltBp])

        let xs = Set(controller.pendingAimOffsets.map { $0.x })
        XCTAssertGreaterThanOrEqual(xs.count, 2, "at least 2 distinct x offsets from base {-2,0,2} + jitter")
    }
}

// MARK: - Divide By Tests

extension ModifierSpellTests {
    func testDivideByReturnsThreeCarriersWithAimOffsets() {
        // divide_by returns N=3 copies of the carrier blueprint
        let fireboltBp = RecipeRegistry.blueprintById["firebolt"]!
        var controller = WandController(wand: Wand(), manaPool: ManaPool(), seed: 12345, wandIndex: 0)
        let results = controller.applyModifierForTest(RecipeRegistry.blueprintById["divide_by"]!, to: [fireboltBp])

        XCTAssertEqual(results.count, 3, "divide_by returns 3 copies of carrier")
        XCTAssertEqual(controller.pendingAimOffsets.count, 3, "divide_by produces 3 aim offsets")
        // Base offsets are -1, 0, +1 on y-axis; jitter adds -1, 0, or 1
        let ys = controller.pendingAimOffsets.map { $0.y }.sorted()
        // i=0: base -1 + jitter [-1,0,1] => [-2, -1, 0]
        // i=1: base  0 + jitter [-1,0,1] => [-1,  0,  1]
        // i=2: base  1 + jitter [-1,0,1] => [ 0,  1,  2]
        XCTAssertTrue(ys[0] >= -2 && ys[0] <= 0, "first offset near -1, got \(ys[0])")
        XCTAssertTrue(ys[1] >= -1 && ys[1] <= 1, "second offset near 0, got \(ys[1])")
        XCTAssertTrue(ys[2] >= 0 && ys[2] <= 2, "third offset near 1, got \(ys[2])")
        XCTAssertEqual(controller.pendingAimOffsets[0].x, 0)
        XCTAssertEqual(controller.pendingAimOffsets[1].x, 0)
        XCTAssertEqual(controller.pendingAimOffsets[2].x, 0)
    }

    func testDivideByDeterministicSameSeedBitIdentical() {
        // Same seed + wandIndex = bit-identical aim offsets
        let fireboltBp = RecipeRegistry.blueprintById["firebolt"]!

        var controller1 = WandController(wand: Wand(), manaPool: ManaPool(), seed: 999, wandIndex: 42)
        let _ = controller1.applyModifierForTest(RecipeRegistry.blueprintById["divide_by"]!, to: [fireboltBp])
        let offsets1 = controller1.pendingAimOffsets

        var controller2 = WandController(wand: Wand(), manaPool: ManaPool(), seed: 999, wandIndex: 42)
        let _ = controller2.applyModifierForTest(RecipeRegistry.blueprintById["divide_by"]!, to: [fireboltBp])
        let offsets2 = controller2.pendingAimOffsets

        XCTAssertEqual(offsets1.count, 3, "first call produces 3 offsets")
        XCTAssertEqual(offsets2.count, 3, "second call produces 3 offsets")
        XCTAssertEqual(offsets1, offsets2, "same seed produces bit-identical aim offsets")
    }

    func testDivideByDifferentSeedProducesDifferentRNGState() {
        // Different seed = different deterministic RNG state after divide_by
        let fireboltBp = RecipeRegistry.blueprintById["firebolt"]!

        var controller1 = WandController(wand: Wand(), manaPool: ManaPool(), seed: 111, wandIndex: 0)
        let _ = controller1.applyModifierForTest(RecipeRegistry.blueprintById["divide_by"]!, to: [fireboltBp])

        var controller2 = WandController(wand: Wand(), manaPool: ManaPool(), seed: 222, wandIndex: 0)
        let _ = controller2.applyModifierForTest(RecipeRegistry.blueprintById["divide_by"]!, to: [fireboltBp])

        XCTAssertNotEqual(controller1.rng, controller2.rng, "different seeds produce different RNG states")
    }

    func testDivideByRecipeResolvesInRegistry() {
        // divide_by recipe exists and has isModifier flag
        let divideByRecipe = RecipeRegistry.standard.recipes.first { $0.id == "divide_by" }
        XCTAssertNotNil(divideByRecipe, "divide_by recipe should exist in standard registry")
        XCTAssertTrue(divideByRecipe?.output.flags.contains(.isModifier) == true, "divide_by should be marked isModifier")
        XCTAssertEqual(divideByRecipe?.output.id, "divide_by", "divide_by recipe output id")
        XCTAssertEqual(divideByRecipe?.output.manaCost, 0, "divide_by mana cost is 0")
        XCTAssertEqual(divideByRecipe?.output.cooldownTicks, 0, "divide_by cooldown is 0")
    }

    func testDivideByTickProducesPendingCastsWithOffsets() throws {
        // Integration: tick() on a wand with [divide_by, firebolt, nil] produces 3 PendingCasts,
        // all with firebolt blueprint, each with an aimOffset.
        let divideByBp = RecipeRegistry.blueprintById["divide_by"]!
        let fireboltBp = RecipeRegistry.blueprintById["firebolt"]!

        var controller = WandController(
            wand: Wand(slots: [Spell(blueprint: divideByBp), Spell(blueprint: fireboltBp), nil], capacity: 3),
            manaPool: ManaPool(),
            seed: 555,
            wandIndex: 7
        )

        let startResult = controller.tryStartCast()
        XCTAssertEqual(startResult, .started, "cast sequence should start")

        // Tick until the carrier fires and modifiers are applied
        var allPending: [WandController.PendingCast] = []
        for _ in 0..<10 {
            allPending.append(contentsOf: controller.tick())
            if !allPending.isEmpty { break }
        }

        let divideByPendings = allPending.filter { $0.blueprint.id == "firebolt" }
        XCTAssertEqual(divideByPendings.count, 3, "divide_by produces 3 firebolt pending casts")
        let offsets = divideByPendings.map { $0.aimOffset }
        XCTAssertEqual(offsets.count, 3, "3 aim offsets produced")
        // At least one offset should be non-zero (jitter makes them distinct)
        let nonZeroOffsets = offsets.filter { $0.x != 0 || $0.y != 0 }
        XCTAssertTrue(nonZeroOffsets.count > 0, "at least one aim offset should be non-zero with jitter")
    }

    func testDivideByDistinctAimDirections() {
        // divide_by produces aim offsets with distinct y values (-1, 0, 1 base + jitter)
        let fireboltBp = RecipeRegistry.blueprintById["firebolt"]!
        var controller = WandController(wand: Wand(), manaPool: ManaPool(), seed: 777, wandIndex: 3)
        let _ = controller.applyModifierForTest(RecipeRegistry.blueprintById["divide_by"]!, to: [fireboltBp])

        let ys = Set(controller.pendingAimOffsets.map { $0.y })
        XCTAssertGreaterThanOrEqual(ys.count, 2, "at least 2 distinct y offsets from base {-1,0,1} + jitter")
    }
}

// MARK: - Test Helpers

private func findSolidGround(in world: CaveWorld, near position: CellPosition, radius: Int = 80) -> CellPosition? {
    for dy in 0..<radius {
        for dx in -radius...radius {
            let pos = CellPosition(x: position.x + dx, y: position.y + dy)
            if let material = world.cells[pos], material.blocksCharacter {
                return pos
            }
        }
    }
    return nil
}
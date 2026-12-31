import XCTest
@testable import SimulationCore

/// trigger / timer / death: a carrier projectile releases the next wand spell
/// as its payload on impact, at age 60, or where it ends.
final class PayloadModifierTests: XCTestCase {

    // MARK: - Helpers

    private func blueprint(_ id: String) -> ProjectileBlueprint {
        RecipeRegistry.blueprintById[id]!
    }

    /// A wand of the given slot ids with no cast delay or recharge.
    private func makeController(_ ids: [String?],
                                startingMana: UInt8 = 100,
                                manaRegenPerTick: UInt8 = 1,
                                spreadDegrees: Int = 0,
                                seed: UInt64 = 1) -> WandController {
        let wand = Wand(slots: ids.map { $0.map { Spell(blueprint: blueprint($0)) } },
                        capacity: ids.count,
                        castDelayTicks: 0, rechargeTimeTicks: 0,
                        manaMax: 255, manaRegenPerTick: manaRegenPerTick,
                        spreadDegrees: spreadDegrees)
        return WandController(wand: wand,
                              manaPool: ManaPool(maximum: 255, regenerationPerTick: manaRegenPerTick,
                                                 startingMana: startingMana),
                              seed: seed, wandIndex: 0)
    }

    /// Starts a sequence and ticks until the wand is idle again.
    private func runSequence(_ controller: inout WandController) -> [WandController.PendingCast] {
        XCTAssertEqual(controller.tryStartCast(), .started)
        var casts: [WandController.PendingCast] = []
        for _ in 0..<20 {
            casts.append(contentsOf: controller.tick())
            if controller.isIdle { break }
        }
        XCTAssertTrue(controller.isIdle, "sequence ends")
        return casts
    }

    /// The registry blueprint `id` carrying `payload` released by `trigger`.
    private func carrier(_ id: String = "firebolt", trigger: PayloadTrigger,
                         payload: String = "ice_shard", maxRange: Int? = nil) -> ProjectileBlueprint {
        var carrier = blueprint(id)
        carrier.maxRange = maxRange
        carrier.payloadTrigger = trigger
        carrier.payloadBlueprintId = payload
        return carrier
    }

    /// A bouncing firebolt carrier (bounce is a `let` flag, so rebuild it).
    private func bouncingCarrier(trigger: PayloadTrigger, maxRange: Int?, payload: String) -> ProjectileBlueprint {
        let base = blueprint("firebolt")
        return ProjectileBlueprint(
            id: base.id,
            name: base.name,
            primaryMaterial: base.primaryMaterial,
            secondaryMaterial: base.secondaryMaterial,
            maxRange: maxRange,
            budgetPerTick: base.budgetPerTick,
            cooldownTicks: base.cooldownTicks,
            manaCost: base.manaCost,
            flags: base.flags.union(.bounce),
            footprint: base.footprint,
            gravityFactor: base.gravityFactor,
            speed: base.speed,
            damageType: base.damageType,
            damageBonus: base.damageBonus,
            payloadTrigger: trigger,
            payloadBlueprintId: payload
        )
    }

    private func projectiles(_ sim: Simulation, _ id: String) -> [ProjectileSnapshot] {
        sim.snapshot.projectiles.filter { $0.blueprintId == id }
    }

    // MARK: - Recipes

    func testPayloadRecipesResolveAsFreeModifiers() {
        for (material, id) in [(Material.gunpowder, "trigger"), (.sand, "timer"), (.blood, "death")] {
            let modifier = blueprint(id)
            XCTAssertTrue(modifier.flags.contains(.isModifier), id)
            XCTAssertEqual(modifier.speed, 0, id)
            XCTAssertEqual(modifier.manaCost, 0, id)
            XCTAssertEqual(modifier.cooldownTicks, 0, id)
            XCTAssertNil(modifier.payloadTrigger, id)
            XCTAssertNil(modifier.payloadBlueprintId, id)
            XCTAssertLessThanOrEqual(modifier.name.count, 15, id)
            // magicLiquid over the material, at every placement in the 3x3.
            for row in 0...1 {
                for column in 0...2 {
                    var grid = CraftingGrid()
                    _ = grid.setSlot(row * 3 + column, material: .magicLiquid, count: 1)
                    _ = grid.setSlot(row * 3 + column + 3, material: material, count: 1)
                    XCTAssertEqual(grid.tryCraft(registry: .standard)?.0.id, id, "\(id) at row \(row) column \(column)")
                }
            }
        }
    }

    // MARK: - Modifier effect

    func testApplyModifierSetsPayloadTriggerOnEveryCopy() {
        let originals = [blueprint("firebolt"), blueprint("ice_shard")]
        let expected: [(String, PayloadTrigger)] = [("trigger", .onImpact), ("timer", .afterTicks(60)),
                                                    ("death", .onDeath)]
        var controller = WandController()
        for (id, trigger) in expected {
            let modified = controller.applyModifierForTest(blueprint(id), to: originals)
            XCTAssertEqual(modified.count, 2)
            for (result, original) in zip(modified, originals) {
                XCTAssertEqual(result.payloadTrigger, trigger, id)
                XCTAssertNil(result.payloadBlueprintId, "\(id) leaves the payload id to the wand")
                var unchanged = result
                unchanged.payloadTrigger = nil
                XCTAssertEqual(unchanged, original, "\(id) changes no other stat")
            }
        }
    }

    // MARK: - Wand wiring

    func testTriggerAttachesNextSpellAndConsumesItsSlot() {
        var controller = makeController(["trigger", "firebolt", "ice_shard"])
        XCTAssertEqual(controller.tryStartCast(), .started)
        XCTAssertTrue(controller.tick().isEmpty, "trigger queues")
        let carrierTick = controller.tick()
        XCTAssertEqual(carrierTick.count, 1)
        XCTAssertEqual(carrierTick.first?.blueprint.id, "firebolt")
        XCTAssertEqual(carrierTick.first?.blueprint.payloadTrigger, .onImpact)
        XCTAssertEqual(carrierTick.first?.blueprint.payloadBlueprintId, "ice_shard")
        XCTAssertEqual(controller.wand.slots[2]?.cooldownRemaining, blueprint("ice_shard").cooldownTicks,
                       "payload slot cooldown is set at the carrier fire")
        var later: [WandController.PendingCast] = []
        for _ in 0..<5 {
            later.append(contentsOf: controller.tick())
        }
        XCTAssertTrue(later.isEmpty, "the payload slot does not fire on its own")
        XCTAssertTrue(controller.isIdle)
    }

    func testPayloadManaSpentOnceAtCarrierFire() {
        var controller = makeController(["trigger", "firebolt", "ice_shard"], manaRegenPerTick: 0)
        XCTAssertEqual(controller.tryStartCast(), .started)
        _ = controller.tick()
        XCTAssertEqual(controller.manaPool.current, 100)
        _ = controller.tick()
        let expected = 100 - Int(blueprint("firebolt").manaCost) - Int(blueprint("ice_shard").manaCost)
        XCTAssertEqual(Int(controller.manaPool.current), expected)
        for _ in 0..<5 {
            _ = controller.tick()
        }
        XCTAssertEqual(Int(controller.manaPool.current), expected, "nothing is spent later")
    }

    func testModifierBetweenCarrierAndPayloadSkipsTheCarrier() {
        var controller = makeController(["trigger", "firebolt", "speed_up", "ice_shard"])
        XCTAssertEqual(controller.tryStartCast(), .started)
        _ = controller.tick()
        let casts = controller.tick()
        XCTAssertEqual(casts.count, 1)
        XCTAssertEqual(casts.first?.blueprint.speed, blueprint("firebolt").speed,
                       "speed_up does not apply to the carrier")
        XCTAssertEqual(casts.first?.blueprint.payloadBlueprintId, "ice_shard")
        XCTAssertEqual(casts.first?.blueprint.payloadModifiers, [.speedUp])
        XCTAssertTrue(controller.modifierQueue.isEmpty)
        XCTAssertEqual(controller.castState, .recharging(remaining: 0), "the sequence ends after the payload slot")
        XCTAssertTrue(controller.tick().isEmpty)
        XCTAssertTrue(controller.isIdle)
    }

    func testModifierBeforeAndAfterTriggerAppliesToCarrier() {
        for slots in [["trigger", "speed_up", "firebolt", "ice_shard"],
                      ["speed_up", "trigger", "firebolt", "ice_shard"]] {
            var controller = makeController(slots)
            let casts = runSequence(&controller)
            XCTAssertEqual(casts.count, 1, "\(slots)")
            XCTAssertEqual(casts.first?.blueprint.id, "firebolt")
            XCTAssertEqual(casts.first?.blueprint.speed, blueprint("firebolt").speed * 2, "\(slots)")
            XCTAssertEqual(casts.first?.blueprint.payloadTrigger, .onImpact, "\(slots)")
            XCTAssertEqual(casts.first?.blueprint.payloadBlueprintId, "ice_shard", "\(slots)")
        }
    }

    func testNoPayloadWhenNothingFollows() {
        var controller = makeController(["trigger", "firebolt"])
        let casts = runSequence(&controller)
        XCTAssertEqual(casts.count, 1)
        XCTAssertNil(casts.first?.blueprint.payloadTrigger)
        XCTAssertNil(casts.first?.blueprint.payloadBlueprintId)
    }

    func testNoPayloadWhenPayloadOnCooldown() {
        var controller = makeController(["trigger", "firebolt", "ice_shard"])
        controller.wand.slots[2]?.cooldownRemaining = 50
        XCTAssertEqual(controller.tryStartCast(), .started)
        _ = controller.tick()
        let casts = controller.tick()
        XCTAssertEqual(casts.count, 1)
        XCTAssertNil(casts.first?.blueprint.payloadTrigger, "carrier fires plain")
        XCTAssertNil(casts.first?.blueprint.payloadBlueprintId)
        XCTAssertEqual(controller.wand.slots[2]?.cooldownRemaining, 48, "payload cooldown is not reset")
        var later: [WandController.PendingCast] = []
        for _ in 0..<5 {
            later.append(contentsOf: controller.tick())
        }
        XCTAssertTrue(later.isEmpty, "the cooling payload slot does not fire")
    }

    func testNoPayloadWhenPayloadUnaffordable() {
        var controller = makeController(["trigger", "firebolt", "ice_shard"], startingMana: 15, manaRegenPerTick: 0)
        let casts = runSequence(&controller)
        XCTAssertEqual(casts.map(\.blueprint.id), ["firebolt"], "no ice_shard cast")
        XCTAssertNil(casts.first?.blueprint.payloadTrigger, "carrier fires plain")
        XCTAssertNil(casts.first?.blueprint.payloadBlueprintId)
        XCTAssertEqual(controller.manaPool.current, 5, "only the carrier is paid")
    }

    func testCancelAndSequenceEndLeaveNoResidue() {
        var controller = makeController(["trigger", "firebolt", "ice_shard"])
        XCTAssertEqual(runSequence(&controller).count, 1)
        // Let both cooldowns run out, then fire the same slots without the trigger.
        for _ in 0..<40 {
            XCTAssertTrue(controller.tick().isEmpty)
        }
        controller.clearSlot(0)
        let casts = runSequence(&controller)
        XCTAssertEqual(casts.map(\.blueprint.id), ["firebolt", "ice_shard"], "both slots fire as their own casts")
        XCTAssertTrue(casts.allSatisfy { $0.blueprint.payloadTrigger == nil && $0.blueprint.payloadBlueprintId == nil })

        var cancelled = makeController(["trigger", "firebolt", "ice_shard"])
        XCTAssertEqual(cancelled.tryStartCast(), .started)
        _ = cancelled.tick()
        XCTAssertEqual(cancelled.modifierQueue.map(\.id), ["trigger"])
        cancelled.cancelCast()
        XCTAssertTrue(cancelled.modifierQueue.isEmpty)
        XCTAssertEqual(cancelled.castState, .recharging(remaining: 0))
    }

    func testRestoredWandWithQueuedTriggerAttachesPayload() {
        var saved = makeController(["trigger", "firebolt", "ice_shard"])
        XCTAssertEqual(saved.tryStartCast(), .started)
        _ = saved.tick()
        let state = saved.saveRuntimeState()
        XCTAssertEqual(state.modifierQueue, ["trigger"])

        var restored = makeController(["trigger", "firebolt", "ice_shard"])
        restored.restoreRuntimeState(state)
        XCTAssertEqual(restored.modifierQueue.map(\.id), ["trigger"])
        let casts = restored.tick()
        XCTAssertEqual(casts.count, 1)
        XCTAssertEqual(casts.first?.blueprint.payloadTrigger, .onImpact)
        XCTAssertEqual(casts.first?.blueprint.payloadBlueprintId, "ice_shard")
    }

    func testMulticastAndDoubleCastCopiesEachCarryThePayload() {
        for (modifier, copies) in [("multicast", 3), ("double_cast", 2)] {
            var controller = makeController([modifier, "trigger", "firebolt", "ice_shard"], manaRegenPerTick: 0)
            let casts = runSequence(&controller)
            XCTAssertEqual(casts.count, copies, modifier)
            XCTAssertTrue(casts.allSatisfy {
                $0.blueprint.id == "firebolt" && $0.blueprint.payloadTrigger == .onImpact
                    && $0.blueprint.payloadBlueprintId == "ice_shard"
            }, modifier)
            let expected = 100 - Int(blueprint("firebolt").manaCost) - Int(blueprint("ice_shard").manaCost)
            XCTAssertEqual(Int(controller.manaPool.current), expected, "\(modifier): payload paid once")
        }
    }

    func testLastPayloadModifierWins() {
        var controller = makeController(["trigger", "timer", "firebolt", "ice_shard"])
        let casts = runSequence(&controller)
        XCTAssertEqual(casts.count, 1)
        XCTAssertEqual(casts.first?.blueprint.payloadTrigger, .afterTicks(60))
        XCTAssertEqual(casts.first?.blueprint.payloadBlueprintId, "ice_shard")
    }

    func testPayloadCastDrawsSpreadOnceForTheCarrier() {
        var withPayload = makeController(["trigger", "firebolt", "ice_shard"], spreadDegrees: 10, seed: 9)
        XCTAssertEqual(runSequence(&withPayload).first?.blueprint.payloadBlueprintId, "ice_shard")
        var single = makeController(["firebolt"], spreadDegrees: 10, seed: 9)
        XCTAssertEqual(runSequence(&single).count, 1)
        XCTAssertEqual(withPayload.rng, single.rng, "the payload draws nothing")

        var otherSeed = makeController(["trigger", "firebolt", "ice_shard"], spreadDegrees: 10, seed: 10)
        _ = runSequence(&otherSeed)
        XCTAssertNotEqual(otherSeed.rng, withPayload.rng)
    }

    // MARK: - Lifecycle

    func testSpawnedCarrierKeepsPayloadFields() throws {
        var sim = Simulation(seed: 1)
        XCTAssertNotEqual(sim.spawnProjectile(blueprint: carrier(trigger: .afterTicks(60)),
                                              origin: CellPosition(x: 0, y: 0),
                                              target: CellPosition(x: 10, y: 0)), 0)
        let entity = try XCTUnwrap(sim.projectiles.first)
        XCTAssertEqual(entity.payloadTrigger, .afterTicks(60))
        XCTAssertEqual(entity.payloadBlueprintId, "ice_shard")
        XCTAssertFalse(entity.payloadFired)
    }

    func testTriggerReleasesAtImpactCellOnImpactTick() throws {
        var sim = Simulation(seed: 1)
        sim.set(.solid, at: CellPosition(x: 10, y: 0))
        _ = sim.spawnProjectile(blueprint: carrier(trigger: .onImpact), origin: CellPosition(x: 0, y: 0),
                                target: CellPosition(x: 20, y: 0), owner: .creature(id: 7, kind: .turretmoth))
        var impactTick: Int?
        for tick in 1...20 {
            try sim.advance()
            if projectiles(sim, "firebolt").isEmpty {
                impactTick = tick
                break
            }
            XCTAssertTrue(projectiles(sim, "ice_shard").isEmpty, "no payload before impact (tick \(tick))")
        }
        XCTAssertEqual(impactTick, 10)
        let payloads = projectiles(sim, "ice_shard")
        XCTAssertEqual(payloads.count, 1)
        XCTAssertEqual(payloads.first?.cell, CellPosition(x: 10, y: 0))
        XCTAssertEqual(payloads.first?.age, 0)
        XCTAssertGreaterThan(payloads.first?.velocity.x ?? 0, 0)
    }

    func testTimerReleasesAtAgeSixtyAtCarrierCell() throws {
        var sim = Simulation(seed: 1)
        _ = sim.spawnProjectile(blueprint: carrier(trigger: .afterTicks(60)), origin: CellPosition(x: 0, y: 0),
                                target: CellPosition(x: 100, y: 0))
        var payloadIds: Set<UInt64> = []
        for tick in 1...70 {
            try sim.advance()
            let payloads = projectiles(sim, "ice_shard")
            payloadIds.formUnion(payloads.map(\.id))
            if tick < 60 {
                XCTAssertTrue(payloads.isEmpty, "no payload at tick \(tick)")
            } else if tick == 60 {
                XCTAssertEqual(payloads.count, 1)
                XCTAssertEqual(payloads.first?.cell, CellPosition(x: 60, y: 0))
                XCTAssertEqual(payloads.first?.age, 0)
                XCTAssertEqual(projectiles(sim, "firebolt").first?.cell, CellPosition(x: 60, y: 0),
                               "the carrier keeps flying")
            }
        }
        XCTAssertEqual(payloadIds.count, 1, "the timer releases once")
        XCTAssertEqual(projectiles(sim, "firebolt").count, 1)
    }

    func testTimerCarrierImpactingBeforeSixtyReleasesNothing() throws {
        var sim = Simulation(seed: 1)
        sim.set(.solid, at: CellPosition(x: 30, y: 0))
        _ = sim.spawnProjectile(blueprint: carrier(trigger: .afterTicks(60)), origin: CellPosition(x: 0, y: 0),
                                target: CellPosition(x: 100, y: 0))
        for tick in 1...70 {
            try sim.advance()
            XCTAssertTrue(projectiles(sim, "ice_shard").isEmpty, "no payload at tick \(tick)")
        }
        XCTAssertTrue(sim.snapshot.projectiles.isEmpty)
    }

    func testDeathReleasesOnRangeExpiry() throws {
        var sim = Simulation(seed: 1)
        _ = sim.spawnProjectile(blueprint: carrier(trigger: .onDeath, maxRange: 30), origin: CellPosition(x: 0, y: 0),
                                target: CellPosition(x: 100, y: 0))
        var releaseTick: Int?
        for tick in 1...40 {
            try sim.advance()
            let payloads = projectiles(sim, "ice_shard")
            if releaseTick == nil, !payloads.isEmpty {
                releaseTick = tick
                XCTAssertEqual(payloads.count, 1)
                XCTAssertEqual(payloads.first?.cell, CellPosition(x: 30, y: 0))
                XCTAssertEqual(payloads.first?.age, 0)
                XCTAssertTrue(projectiles(sim, "firebolt").isEmpty, "the carrier ended this tick")
            }
        }
        XCTAssertEqual(releaseTick, 31)
    }

    func testDeathReleasesOnImpact() throws {
        var sim = Simulation(seed: 1)
        sim.set(.solid, at: CellPosition(x: 10, y: 0))
        _ = sim.spawnProjectile(blueprint: carrier(trigger: .onDeath), origin: CellPosition(x: 0, y: 0),
                                target: CellPosition(x: 20, y: 0))
        for _ in 1...10 {
            try sim.advance()
        }
        XCTAssertTrue(projectiles(sim, "firebolt").isEmpty)
        let payloads = projectiles(sim, "ice_shard")
        XCTAssertEqual(payloads.count, 1)
        XCTAssertEqual(payloads.first?.cell, CellPosition(x: 10, y: 0))
        XCTAssertEqual(payloads.first?.age, 0)
    }

    func testBouncingCarrierReleasesExactlyOnce() throws {
        // Walls on both sides: the carrier bounces at x=3, then at x=-6. The
        // bomb payload falls out of row 0, so it leaves the far wall standing.
        func run(_ trigger: PayloadTrigger, maxRange: Int?) throws -> (firstTick: Int?, first: ProjectileSnapshot?,
                                                                         ids: Set<UInt64>, bouncedTwice: Bool) {
            var sim = Simulation(seed: 1)
            sim.set(.solid, at: CellPosition(x: 3, y: 0))
            sim.set(.solid, at: CellPosition(x: -6, y: 0))
            _ = sim.spawnProjectile(blueprint: bouncingCarrier(trigger: trigger, maxRange: maxRange, payload: "bomb"),
                                    origin: CellPosition(x: 0, y: 0), target: CellPosition(x: 10, y: 0))
            var firstTick: Int?
            var first: ProjectileSnapshot?
            var ids: Set<UInt64> = []
            var bouncedTwice = false
            for tick in 1...40 {
                try sim.advance()
                let payloads = projectiles(sim, "bomb")
                if firstTick == nil, let payload = payloads.first {
                    firstTick = tick
                    first = payload
                }
                ids.formUnion(payloads.map(\.id))
                if tick == 13 {
                    XCTAssertEqual(sim.material(at: CellPosition(x: -6, y: 0)), .solid, "far wall stands")
                    if let carrier = projectiles(sim, "firebolt").first {
                        bouncedTwice = carrier.cell == CellPosition(x: -5, y: 0) && carrier.velocity.x > 0
                    }
                }
            }
            return (firstTick, first, ids, bouncedTwice)
        }

        let impact = try run(.onImpact, maxRange: nil)
        XCTAssertTrue(impact.bouncedTwice)
        XCTAssertEqual(impact.firstTick, 3)
        XCTAssertEqual(impact.first?.cell, CellPosition(x: 3, y: 0))
        XCTAssertLessThan(impact.first?.velocity.x ?? 0, 0, "the payload takes the reflected velocity")
        XCTAssertEqual(impact.ids.count, 1, "later bounces release nothing")

        // 3 cells out, 9 back, 8 out again: range 20 ends at x=2 on tick 21.
        let death = try run(.onDeath, maxRange: 20)
        XCTAssertTrue(death.bouncedTwice)
        XCTAssertEqual(death.firstTick, 21)
        XCTAssertEqual(death.first?.cell, CellPosition(x: 2, y: 0))
        XCTAssertGreaterThan(death.first?.velocity.x ?? 0, 0)
        XCTAssertEqual(death.ids.count, 1)
    }

    func testBouncingCarrierTimerIgnoresBouncesAndFiresOnceAtAgeSixty() throws {
        var sim = Simulation(seed: 1)
        sim.set(.solid, at: CellPosition(x: 3, y: 0))
        sim.set(.solid, at: CellPosition(x: -6, y: 0))
        _ = sim.spawnProjectile(blueprint: bouncingCarrier(trigger: .afterTicks(60), maxRange: nil, payload: "bomb"),
                                origin: CellPosition(x: 0, y: 0), target: CellPosition(x: 10, y: 0))
        var ids: Set<UInt64> = []
        for tick in 1...80 {
            try sim.advance()
            let payloads = projectiles(sim, "bomb")
            ids.formUnion(payloads.map(\.id))
            if tick < 60 {
                XCTAssertTrue(payloads.isEmpty, "bounces release nothing (tick \(tick))")
            } else if tick == 60 {
                XCTAssertEqual(payloads.count, 1)
                XCTAssertEqual(payloads.first?.cell, projectiles(sim, "firebolt").first?.cell,
                               "released at the carrier's cell")
                XCTAssertEqual(payloads.first?.age, 0)
            }
        }
        XCTAssertEqual(ids.count, 1, "the timer releases once however often the carrier bounced")
        XCTAssertEqual(projectiles(sim, "firebolt").count, 1, "the carrier keeps bouncing")
    }

    func testDiggingCarrierReleasesOnImpactAndTimer() throws {
        var sim = Simulation(seed: 1)
        sim.set(.solid, at: CellPosition(x: 0, y: -10))
        _ = sim.spawnProjectile(blueprint: carrier("dig_bolt", trigger: .onImpact), origin: CellPosition(x: 0, y: 0),
                                target: CellPosition(x: 0, y: -20))
        var impactTick: Int?
        for tick in 1...20 {
            try sim.advance()
            if projectiles(sim, "dig_bolt").isEmpty {
                impactTick = tick
                break
            }
            XCTAssertTrue(projectiles(sim, "ice_shard").isEmpty, "no payload before impact (tick \(tick))")
        }
        XCTAssertNotNil(impactTick)
        let payloads = projectiles(sim, "ice_shard")
        XCTAssertEqual(payloads.count, 1)
        XCTAssertEqual(payloads.first?.cell, CellPosition(x: 0, y: -10))
        XCTAssertEqual(payloads.first?.age, 0)
        XCTAssertLessThan(payloads.first?.velocity.y ?? 0, 0)

        var timed = Simulation(seed: 1)
        _ = timed.spawnProjectile(blueprint: carrier("dig_bolt", trigger: .afterTicks(3)),
                                  origin: CellPosition(x: 0, y: 0), target: CellPosition(x: 0, y: -20))
        for tick in 1...3 {
            try timed.advance()
            XCTAssertEqual(projectiles(timed, "ice_shard").isEmpty, tick < 3, "tick \(tick)")
        }
        let carrierCell = try XCTUnwrap(projectiles(timed, "dig_bolt").first).cell
        XCTAssertEqual(projectiles(timed, "ice_shard").first?.cell, carrierCell)
    }

    func testUnknownPayloadIdSpawnsNothing() throws {
        var sim = Simulation(seed: 1)
        sim.set(.solid, at: CellPosition(x: 10, y: 0))
        _ = sim.spawnProjectile(blueprint: carrier(trigger: .onImpact, payload: "no_such_spell"),
                                origin: CellPosition(x: 0, y: 0), target: CellPosition(x: 20, y: 0))
        for _ in 1...12 {
            try sim.advance()
        }
        XCTAssertTrue(sim.snapshot.projectiles.isEmpty)
    }

    func testZeroVelocityReleaseSpawnsNothing() throws {
        // lava_lob straight up: vy 384 -> 256 -> 128 -> 0 after three ticks.
        var sim = Simulation(seed: 1)
        _ = sim.spawnProjectile(blueprint: carrier("lava_lob", trigger: .afterTicks(3)),
                                origin: CellPosition(x: 0, y: 0), target: CellPosition(x: 0, y: 10))
        for tick in 1...6 {
            try sim.advance()
            XCTAssertTrue(projectiles(sim, "ice_shard").isEmpty, "tick \(tick)")
            if tick == 3 {
                XCTAssertEqual(projectiles(sim, "lava_lob").first?.velocity, FixedPoint(x: 0, y: 0))
            }
        }
        XCTAssertEqual(projectiles(sim, "lava_lob").count, 1, "the carrier keeps flying")
        XCTAssertEqual(sim.projectiles.first?.payloadFired, true, "the release is used up")
    }

    func testWorldEdgeImpactReleasesNothing() throws {
        let edge = Simulation.coordinateBounds.upperBound
        var sim = Simulation(seed: 1)
        _ = sim.spawnProjectile(blueprint: carrier(trigger: .onImpact), origin: CellPosition(x: edge - 3, y: 0),
                                target: CellPosition(x: edge + 10, y: 0))
        for _ in 1...6 {
            try sim.advance()
        }
        XCTAssertTrue(sim.snapshot.projectiles.isEmpty, "the carrier ended at the edge, nothing was released")
    }

    func testPayloadInheritsOwner() throws {
        // The payload starts at the wall at x=10 and crosses the owner's body cell at x=14.
        func payloadSurvivesOwnerCell(owner: ProjectileOwner) throws -> Bool {
            var sim = Simulation(seed: 1)
            sim.set(.solid, at: CellPosition(x: 10, y: 0))
            sim.set(.solid, at: CellPosition(x: 14, y: 0))
            sim.ownerBody = CellRect(minX: 14, minY: 0, maxX: 14, maxY: 0)
            _ = sim.spawnProjectile(blueprint: carrier(trigger: .onImpact), origin: CellPosition(x: 0, y: 0),
                                    target: CellPosition(x: 20, y: 0), owner: owner)
            for _ in 1...10 {
                try sim.advance()
            }
            XCTAssertEqual(sim.projectiles.map { $0.owner }, [owner], "payload owner")
            for _ in 1...2 {
                try sim.advance()
            }
            return !projectiles(sim, "ice_shard").isEmpty
        }
        XCTAssertTrue(try payloadSurvivesOwnerCell(owner: .creature(id: 7, kind: .turretmoth)), "owner 7's payload passes its body")
        XCTAssertFalse(try payloadSurvivesOwnerCell(owner: .world), "an unowned payload impacts there")
    }

    // MARK: - Determinism

    func testPayloadFlightReplaysBitIdentically() throws {
        func replay() throws -> (snapshots: [SimulationSnapshot], sawBomb: Bool) {
            var sim = Simulation(seed: 5)
            for x in -10...160 {
                sim.set(.solid, at: CellPosition(x: x, y: 0))
            }
            var controller = makeController(["timer", "firebolt", "bomb"], seed: 3)
            var snapshots: [SimulationSnapshot] = []
            var sawBomb = false
            for _ in 0..<150 {
                if controller.isIdle {
                    _ = controller.tryStartCast()
                }
                for cast in controller.tick() {
                    _ = sim.spawnProjectile(blueprint: cast.blueprint, origin: CellPosition(x: 0, y: 10),
                                            target: CellPosition(x: 100 + cast.aimOffset.x, y: 10 + cast.aimOffset.y),
                                            owner: .player)
                }
                try sim.advance()
                snapshots.append(sim.snapshot)
                sawBomb = sawBomb || sim.snapshot.projectiles.contains { $0.blueprintId == "bomb" }
            }
            return (snapshots, sawBomb)
        }
        let first = try replay()
        let second = try replay()
        XCTAssertTrue(first.sawBomb, "the timer releases the bomb payload")
        XCTAssertEqual(first.snapshots.count, second.snapshots.count)
        for (index, (a, b)) in zip(first.snapshots, second.snapshots).enumerated() {
            XCTAssertEqual(a.projectiles, b.projectiles, "projectiles at tick \(index + 1)")
            XCTAssertEqual(a.digest, b.digest, "digest at tick \(index + 1)")
            XCTAssertEqual(a, b, "snapshot at tick \(index + 1)")
        }
    }
}

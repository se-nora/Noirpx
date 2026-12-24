import XCTest
@testable import SimulationCore

/// A payload spell can carry its own payload: `[trigger, A, trigger, B, C]`
/// builds the chain A -> B -> C, at most `maxPayloadDepth` hops deep.
final class NestedPayloadTests: XCTestCase {

    private typealias Controller = WandController

    // MARK: - Helpers

    private func blueprint(_ id: String) -> ProjectileBlueprint {
        RecipeRegistry.blueprintById[id]!
    }

    /// A wand of the given slot ids. Mana regenerates `manaRegenPerTick` per tick.
    private func makeController(_ ids: [String?],
                                startingMana: UInt8 = 100,
                                manaRegenPerTick: UInt8 = 0,
                                castDelay: Int = 0,
                                recharge: Int = 0,
                                spreadDegrees: Int = 0,
                                seed: UInt64 = 1) -> Controller {
        let wand = Wand(slots: ids.map { $0.map { Spell(blueprint: blueprint($0)) } },
                        capacity: ids.count,
                        castDelayTicks: castDelay, rechargeTimeTicks: recharge,
                        manaMax: 255, manaRegenPerTick: manaRegenPerTick,
                        spreadDegrees: spreadDegrees)
        return Controller(wand: wand,
                          manaPool: ManaPool(maximum: 255, regenerationPerTick: manaRegenPerTick,
                                             startingMana: startingMana),
                          seed: seed, wandIndex: 0)
    }

    /// Starts a sequence and ticks until the wand is idle again.
    private func runSequence(_ controller: inout Controller) -> [Controller.PendingCast] {
        XCTAssertEqual(controller.tryStartCast(), .started)
        var casts: [Controller.PendingCast] = []
        for _ in 0..<20 {
            casts.append(contentsOf: controller.tick())
            if controller.isIdle { break }
        }
        XCTAssertTrue(controller.isIdle, "sequence ends")
        return casts
    }

    /// Ticks `count` times; element 0 is tick 1 of the log.
    private func runTicks(_ controller: inout Controller, _ count: Int) -> [[Controller.PendingCast]] {
        (0..<count).map { _ in controller.tick() }
    }

    /// The source slot index of every cast, per tick.
    private func slots(_ log: [[Controller.PendingCast]]) -> [[Int]] {
        log.map { $0.map(\.slotIndex) }
    }

    /// The registry blueprint `id` carrying `payload` released by `trigger`.
    private func carrier(_ id: String = "firebolt", trigger: PayloadTrigger,
                         payload: String, nested: [PayloadLink] = []) -> ProjectileBlueprint {
        var carrier = blueprint(id)
        carrier.payloadTrigger = trigger
        carrier.payloadBlueprintId = payload
        carrier.nestedPayloads = nested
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

    private func entities(_ sim: Simulation, _ id: String) -> [ProjectileEntity] {
        sim.projectiles.filter { $0.blueprintId == id }
    }

    private func cost(_ id: String) -> Int {
        Int(blueprint(id).manaCost)
    }

    // MARK: - Wand layouts

    func testTwoHopLayoutBuildsOneCastWithTwoLinkChain() {
        var controller = makeController(["trigger", "firebolt", "trigger", "ice_shard", "waterjet"])
        XCTAssertEqual(controller.tryStartCast(), .started)
        let log = runTicks(&controller, 2)
        XCTAssertTrue(log[0].isEmpty, "tick 1 queues the trigger")
        let casts = log.flatMap { $0 }
        XCTAssertEqual(casts.count, 1)
        let cast = casts[0]
        XCTAssertEqual(cast.slotIndex, 1)
        XCTAssertEqual(cast.blueprint.id, "firebolt")
        XCTAssertEqual(cast.blueprint.payloadTrigger, .onImpact)
        XCTAssertEqual(cast.blueprint.payloadBlueprintId, "ice_shard")
        XCTAssertEqual(cast.blueprint.nestedPayloads, [PayloadLink(trigger: .onImpact, blueprintId: "waterjet")])
        XCTAssertEqual(Int(controller.manaPool.current), 100 - cost("firebolt") - cost("ice_shard") - cost("waterjet"))
        XCTAssertEqual(Int(controller.manaPool.current), 72)
        XCTAssertEqual(controller.drainCastEvents().map(\.manaCost), [10], "the cast event keeps the carrier's cost")
        XCTAssertEqual(controller.castState, .recharging(remaining: 0))
        XCTAssertTrue(controller.modifierQueue.isEmpty)
    }

    func testWandDepthCapStopsAtTwoHops() {
        var controller = makeController(["trigger", "firebolt", "trigger", "ice_shard",
                                         "trigger", "waterjet", "golden_touch"])
        XCTAssertEqual(controller.tryStartCast(), .started)
        let log = runTicks(&controller, 4)
        XCTAssertTrue(log[0].isEmpty, "tick 1 queues the trigger")
        XCTAssertEqual(log[1].count, 1)
        XCTAssertEqual(log[1].first?.slotIndex, 1)
        XCTAssertEqual(log[1].first?.blueprint.payloadBlueprintId, "ice_shard")
        XCTAssertEqual(log[1].first?.blueprint.nestedPayloads, [PayloadLink(trigger: .onImpact, blueprintId: "waterjet")])
        XCTAssertEqual(slots(log), [[], [1], [6], []], "firebolt at tick 2, golden_touch at tick 3")
        let third = log[2].first
        XCTAssertEqual(third?.blueprint.id, "golden_touch")
        XCTAssertNil(third?.blueprint.payloadTrigger, "the slot-4 trigger is consumed by the chain, not queued")
        XCTAssertNil(third?.blueprint.payloadBlueprintId)
        XCTAssertEqual(third?.blueprint.nestedPayloads, [])
        XCTAssertTrue(controller.modifierQueue.isEmpty)
        XCTAssertEqual(Int(controller.manaPool.current), 100 - 10 - 10 - 8 - 18)
        XCTAssertEqual(Int(controller.manaPool.current), 54)
    }

    func testNoTriggerPayloadEndsChain() {
        var controller = makeController(["trigger", "firebolt", "ice_shard"])
        XCTAssertEqual(controller.tryStartCast(), .started)
        let casts = runTicks(&controller, 2).flatMap { $0 }
        XCTAssertEqual(casts.count, 1)
        XCTAssertEqual(casts.first?.blueprint.payloadBlueprintId, "ice_shard")
        XCTAssertEqual(casts.first?.blueprint.nestedPayloads, [])
        XCTAssertEqual(controller.castState, .recharging(remaining: 0))
    }

    func testEveryCopyCarriesAndReleasesTheChain() throws {
        for (modifier, copies) in [("multicast", 3), ("double_cast", 2)] {
            var controller = makeController([modifier, "trigger", "firebolt", "trigger", "golden_touch", "waterjet"])
            let casts = runSequence(&controller)
            XCTAssertEqual(casts.count, copies, modifier)
            XCTAssertTrue(casts.allSatisfy {
                $0.blueprint.id == "firebolt" && $0.blueprint.payloadTrigger == .onImpact
                    && $0.blueprint.payloadBlueprintId == "golden_touch"
                    && $0.blueprint.nestedPayloads == [PayloadLink(trigger: .onImpact, blueprintId: "waterjet")]
            }, modifier)
            XCTAssertEqual(Int(controller.manaPool.current),
                           100 - cost("firebolt") - cost("golden_touch") - cost("waterjet"),
                           "\(modifier): the payloads are paid once")
            XCTAssertEqual(Int(controller.manaPool.current), 64, modifier)

            var sim = Simulation(seed: 1)
            for y in -6...6 {
                sim.set(.solid, at: CellPosition(x: 10, y: y))
                sim.set(.solid, at: CellPosition(x: 20, y: y))
            }
            for (cast, y) in zip(casts, [-4, 0, 4]) {
                _ = sim.spawnProjectile(blueprint: cast.blueprint, origin: CellPosition(x: 0, y: y),
                                        target: CellPosition(x: 40, y: y))
            }
            var idsByKind: [String: Set<UInt64>] = [:]
            for _ in 1...40 {
                try sim.advance()
                for snapshot in sim.snapshot.projectiles {
                    idsByKind[snapshot.blueprintId, default: []].insert(snapshot.id)
                }
            }
            XCTAssertEqual(idsByKind["firebolt"]?.count, copies, "\(modifier): firebolts")
            XCTAssertEqual(idsByKind["golden_touch"]?.count, copies, "\(modifier): golden_touch releases")
            XCTAssertEqual(idsByKind["waterjet"]?.count, copies, "\(modifier): waterjet releases")
        }
    }

    func testTruncationFallbacks() {
        let layout = ["trigger", "firebolt", "trigger", "ice_shard", "waterjet"]

        // (a) The waterjet slot is cooling down.
        var cooling = makeController(layout)
        cooling.wand.slots[4]?.cooldownRemaining = 50
        XCTAssertEqual(cooling.tryStartCast(), .started)
        XCTAssertTrue(cooling.tick().isEmpty, "tick 1 queues the trigger")
        let coolingCasts = cooling.tick()
        XCTAssertEqual(cooling.castState, .casting(spellIndex: 4, delayRemaining: 0))
        XCTAssertTrue(cooling.tick().isEmpty, "the cooling waterjet is skipped")
        XCTAssertEqual(cooling.castState, .recharging(remaining: 0))
        XCTAssertTrue(cooling.tick().isEmpty)
        XCTAssertEqual(coolingCasts.map(\.blueprint.id), ["firebolt"])
        XCTAssertEqual(coolingCasts.first?.blueprint.payloadBlueprintId, "ice_shard")
        XCTAssertEqual(coolingCasts.first?.blueprint.nestedPayloads, [])
        XCTAssertEqual(Int(cooling.manaPool.current), 100 - 10 - 10)
        XCTAssertEqual(Int(cooling.manaPool.current), 80)
        XCTAssertEqual(cooling.wand.slots[4]?.cooldownRemaining, 50 - 4,
                       "the cooling waterjet is not reset")
        XCTAssertEqual(cooling.castState, .idle)

        // (b) Waterjet is unaffordable: 20 mana pays the carrier and ice_shard only.
        var broke = makeController(layout, startingMana: 20)
        XCTAssertEqual(broke.tryStartCast(), .started)
        var brokeCasts: [Controller.PendingCast] = []
        var brokeTicks = 0
        while !broke.isIdle || brokeTicks == 0 {
            brokeCasts.append(contentsOf: broke.tick())
            brokeTicks += 1
            XCTAssertLessThan(brokeTicks, 20)
        }
        XCTAssertEqual(brokeCasts.map(\.blueprint.id), ["firebolt"])
        XCTAssertEqual(brokeCasts.first?.blueprint.payloadBlueprintId, "ice_shard")
        XCTAssertEqual(brokeCasts.first?.blueprint.nestedPayloads, [])
        XCTAssertEqual(broke.manaPool.current, 0)
        XCTAssertEqual(broke.castState, .idle)
    }

    func testHopOneTruncationLeavesCarrierPlain() {
        var controller = makeController(["trigger", "firebolt", "trigger", "ice_shard", "waterjet"])
        controller.wand.slots[3]?.cooldownRemaining = 50
        XCTAssertEqual(controller.tryStartCast(), .started)
        var casts: [Controller.PendingCast] = []
        var ticks = 0
        while !controller.isIdle || ticks == 0 {
            casts.append(contentsOf: controller.tick())
            ticks += 1
            XCTAssertLessThan(ticks, 20)
        }
        XCTAssertEqual(casts.map(\.blueprint.id), ["firebolt", "waterjet"])
        XCTAssertEqual(casts.map(\.slotIndex), [1, 4])
        for cast in casts {
            XCTAssertNil(cast.blueprint.payloadTrigger, cast.blueprint.id)
            XCTAssertNil(cast.blueprint.payloadBlueprintId, cast.blueprint.id)
            XCTAssertEqual(cast.blueprint.nestedPayloads, [], cast.blueprint.id)
        }
        XCTAssertEqual(Int(controller.manaPool.current), 100 - 10 - 8)
        XCTAssertEqual(Int(controller.manaPool.current), 82)
        XCTAssertEqual(controller.wand.slots[3]?.cooldownRemaining, UInt16(max(0, 50 - ticks)),
                       "the cooling ice_shard is not reset")
        XCTAssertTrue(controller.modifierQueue.isEmpty)
    }

    func testTrailingPayloadModifierIsDropped() {
        var controller = makeController(["trigger", "firebolt", "trigger", "ice_shard"])
        XCTAssertEqual(controller.tryStartCast(), .started)
        let casts = runTicks(&controller, 2).flatMap { $0 }
        XCTAssertEqual(casts.count, 1)
        XCTAssertEqual(casts.first?.blueprint.payloadBlueprintId, "ice_shard")
        XCTAssertEqual(casts.first?.blueprint.nestedPayloads, [])
        XCTAssertTrue(controller.modifierQueue.isEmpty)
        XCTAssertEqual(controller.castState, .recharging(remaining: 0))
    }

    func testGapTriggerKindsMapThrough() {
        var controller = makeController(["timer", "firebolt", "death", "ice_shard", "waterjet"])
        let casts = runSequence(&controller)
        XCTAssertEqual(casts.count, 1)
        XCTAssertEqual(casts.first?.blueprint.payloadTrigger, .afterTicks(60))
        XCTAssertEqual(casts.first?.blueprint.payloadBlueprintId, "ice_shard")
        XCTAssertEqual(casts.first?.blueprint.nestedPayloads, [PayloadLink(trigger: .onDeath, blueprintId: "waterjet")])
    }

    func testLastPayloadModifierWinsWithinAGap() {
        var controller = makeController(["trigger", "firebolt", "trigger", "timer", "ice_shard", "waterjet"])
        let casts = runSequence(&controller)
        XCTAssertEqual(casts.count, 1)
        XCTAssertEqual(casts.first?.blueprint.payloadTrigger, .onImpact)
        XCTAssertEqual(casts.first?.blueprint.payloadBlueprintId, "ice_shard")
        XCTAssertEqual(casts.first?.blueprint.nestedPayloads,
                       [PayloadLink(trigger: .afterTicks(60), blueprintId: "waterjet")])
    }

    func testStatModifierInAGapAppliesToItsPayload() {
        var controller = makeController(["trigger", "firebolt", "trigger", "speed_up", "ice_shard", "waterjet"])
        XCTAssertEqual(controller.tryStartCast(), .started)
        _ = controller.tick()
        let casts = controller.tick()
        XCTAssertEqual(casts.count, 1)
        XCTAssertEqual(casts.first?.blueprint.payloadBlueprintId, "ice_shard")
        XCTAssertEqual(casts.first?.blueprint.nestedPayloads, [PayloadLink(trigger: .onImpact, blueprintId: "waterjet")])
        XCTAssertEqual(casts.first?.blueprint.speed, blueprint("firebolt").speed,
                       "speed_up does not apply to the carrier")
        XCTAssertEqual(casts.first?.blueprint.payloadModifiers, [.speedUp])
        XCTAssertTrue(controller.modifierQueue.isEmpty, "the gap modifier is consumed by the chain, not queued")
        XCTAssertEqual(controller.castState, .recharging(remaining: 0))
        XCTAssertTrue(controller.tick().isEmpty)
        XCTAssertTrue(controller.modifierQueue.isEmpty)
        XCTAssertTrue(controller.isIdle)
    }

    func testDrawManyWindowCarriesChain() {
        // (a) The window is slots 1-2; the chain reaches past it to slots 4-5.
        var reaching = makeController(["draw_many", "trigger", "firebolt", "trigger", "ice_shard",
                                       "waterjet", "golden_touch"], castDelay: 3, recharge: 5)
        XCTAssertEqual(reaching.tryStartCast(), .started)
        var log: [[Controller.PendingCast]] = [reaching.tick()]
        XCTAssertEqual(log[0].count, 1)
        XCTAssertEqual(log[0].first?.blueprint.id, "firebolt")
        XCTAssertEqual(log[0].first?.blueprint.payloadBlueprintId, "ice_shard")
        XCTAssertEqual(log[0].first?.blueprint.nestedPayloads, [PayloadLink(trigger: .onImpact, blueprintId: "waterjet")])
        XCTAssertEqual(Int(reaching.manaPool.current), 72)
        XCTAssertEqual(reaching.castState, .casting(spellIndex: 6, delayRemaining: 3))
        XCTAssertTrue(reaching.modifierQueue.isEmpty)
        log.append(contentsOf: runTicks(&reaching, 4))
        XCTAssertEqual(slots(log), [[2], [], [], [], [6]])
        XCTAssertEqual(log[4].first?.blueprint.id, "golden_touch")
        XCTAssertNil(log[4].first?.blueprint.payloadTrigger)
        XCTAssertNil(log[4].first?.blueprint.payloadBlueprintId)
        XCTAssertEqual(Int(reaching.manaPool.current), 54)
        XCTAssertEqual(reaching.castState, .recharging(remaining: 5))
        XCTAssertEqual(reaching.drainCastEvents().map(\.spellId), ["firebolt", "golden_touch"],
                       "no slot fires twice")

        // (b) A timer queued before draw_many: the window is slots 2-3, the chain ends at slot 5.
        var queued = makeController(["timer", "draw_many", "firebolt", "trigger", "ice_shard", "waterjet"],
                                    castDelay: 3, recharge: 5)
        XCTAssertEqual(queued.tryStartCast(), .started)
        let queuedLog = runTicks(&queued, 5)
        XCTAssertEqual(slots(queuedLog), [[], [], [], [], [2]])
        let cast = queuedLog[4].first
        XCTAssertEqual(cast?.blueprint.payloadTrigger, .afterTicks(60))
        XCTAssertEqual(cast?.blueprint.payloadBlueprintId, "ice_shard")
        XCTAssertEqual(cast?.blueprint.nestedPayloads, [PayloadLink(trigger: .onImpact, blueprintId: "waterjet")])
        XCTAssertEqual(Int(queued.manaPool.current), 72)
        XCTAssertTrue(queued.modifierQueue.isEmpty)
        XCTAssertEqual(queued.castState, .recharging(remaining: 5))
        XCTAssertEqual(queued.drainCastEvents().map(\.spellId), ["firebolt"])
    }

    // MARK: - Flight

    func testTwoHopTimerChainReleasesEachHopOnceInOpenAir() throws {
        let owner = ProjectileOwner.creature(id: 7, kind: .turretmoth)
        var sim = Simulation(seed: 1)
        let carrier = carrier(trigger: .afterTicks(60), payload: "waterjet",
                              nested: [PayloadLink(trigger: .afterTicks(60), blueprintId: "ice_shard")])
        _ = sim.spawnProjectile(blueprint: carrier, origin: CellPosition(x: 0, y: 0),
                                target: CellPosition(x: 100, y: 0), owner: owner)
        var firstSeen: [String: (tick: Int, cell: CellPosition, age: UInt16, owner: ProjectileOwner)] = [:]
        var ids: [String: Set<UInt64>] = [:]
        for tick in 1...130 {
            try sim.advance()
            for snapshot in sim.snapshot.projectiles {
                ids[snapshot.blueprintId, default: []].insert(snapshot.id)
                if firstSeen[snapshot.blueprintId] == nil, let entity = sim.projectiles.first(where: { $0.id == snapshot.id }) {
                    firstSeen[snapshot.blueprintId] = (tick, snapshot.cell, snapshot.age, entity.owner)
                }
            }
        }
        XCTAssertEqual(ids["firebolt"]?.count, 1)
        XCTAssertEqual(ids["waterjet"]?.count, 1)
        XCTAssertEqual(ids["ice_shard"]?.count, 1)
        let waterjet = try XCTUnwrap(firstSeen["waterjet"])
        let iceShard = try XCTUnwrap(firstSeen["ice_shard"])
        XCTAssertEqual(waterjet.tick, 60)
        XCTAssertEqual(waterjet.cell, CellPosition(x: 60, y: 0))
        XCTAssertEqual(waterjet.age, 0)
        XCTAssertEqual(waterjet.owner, owner)
        XCTAssertGreaterThan(iceShard.tick, waterjet.tick)
        XCTAssertEqual(iceShard.age, 0)
        XCTAssertEqual(iceShard.owner, owner)
        XCTAssertEqual(iceShard.tick, 120, "the waterjet's timer runs from its own age 0")
        XCTAssertEqual(iceShard.cell, CellPosition(x: 300, y: 0), "the waterjet flew 60 ticks at 4 cells per tick")
    }

    func testSimDepthCapNeverSpawnsThirdHop() throws {
        var sim = Simulation(seed: 1)
        let carrier = carrier(trigger: .afterTicks(5), payload: "golden_touch",
                              nested: [PayloadLink(trigger: .afterTicks(5), blueprintId: "waterjet"),
                                       PayloadLink(trigger: .afterTicks(5), blueprintId: "ice_shard")])
        _ = sim.spawnProjectile(blueprint: carrier, origin: CellPosition(x: 0, y: 0),
                                target: CellPosition(x: 100, y: 0))
        var goldenTick: Int?
        var waterjetTick: Int?
        var waterjetId: UInt64?
        for tick in 1...60 {
            try sim.advance()
            if goldenTick == nil, let golden = entities(sim, "golden_touch").first {
                goldenTick = tick
                XCTAssertEqual(golden.payloadDepth, 1)
                XCTAssertEqual(golden.payloadTrigger, .afterTicks(5))
                XCTAssertEqual(golden.payloadBlueprintId, "waterjet")
                XCTAssertEqual(golden.nestedPayloads, [PayloadLink(trigger: .afterTicks(5), blueprintId: "ice_shard")])
                XCTAssertEqual(projectiles(sim, "golden_touch").first?.age, 0)
            }
            if waterjetTick == nil, let waterjet = entities(sim, "waterjet").first {
                waterjetTick = tick
                waterjetId = waterjet.id
                XCTAssertEqual(waterjet.payloadDepth, 0)
                XCTAssertEqual(waterjet.payloadTrigger, .afterTicks(5))
                XCTAssertEqual(waterjet.payloadBlueprintId, "ice_shard")
                XCTAssertEqual(waterjet.nestedPayloads, [])
                XCTAssertFalse(waterjet.payloadFired)
                XCTAssertEqual(projectiles(sim, "waterjet").first?.age, 0)
            }
            if let waterjetId, let waterjet = sim.projectiles.first(where: { $0.id == waterjetId }) {
                XCTAssertFalse(waterjet.payloadFired, "a depth-0 projectile never releases (tick \(tick))")
            }
            XCTAssertTrue(projectiles(sim, "ice_shard").isEmpty, "no third hop at tick \(tick)")
        }
        XCTAssertEqual(goldenTick, 5)
        XCTAssertEqual(waterjetTick, 10)
    }

    func testEachLevelReleasesOnceUnderBounce() throws {
        var sim = Simulation(seed: 1)
        sim.set(.solid, at: CellPosition(x: 3, y: 0))
        sim.set(.solid, at: CellPosition(x: -6, y: 0))
        var carrier = bouncingCarrier(trigger: .onImpact, maxRange: nil, payload: "golden_touch")
        carrier.nestedPayloads = [PayloadLink(trigger: .onImpact, blueprintId: "waterjet")]
        _ = sim.spawnProjectile(blueprint: carrier, origin: CellPosition(x: 0, y: 0),
                                target: CellPosition(x: 10, y: 0))
        var firstSeen: [String: (tick: Int, snapshot: ProjectileSnapshot)] = [:]
        var ids: [String: Set<UInt64>] = [:]
        for tick in 1...40 {
            try sim.advance()
            for snapshot in sim.snapshot.projectiles {
                ids[snapshot.blueprintId, default: []].insert(snapshot.id)
                if firstSeen[snapshot.blueprintId] == nil {
                    firstSeen[snapshot.blueprintId] = (tick, snapshot)
                }
            }
        }
        let golden = try XCTUnwrap(firstSeen["golden_touch"])
        XCTAssertEqual(golden.tick, 3)
        XCTAssertEqual(golden.snapshot.cell, CellPosition(x: 3, y: 0))
        XCTAssertEqual(golden.snapshot.age, 0)
        XCTAssertLessThan(golden.snapshot.velocity.x, 0, "the payload takes the reflected velocity")
        let waterjet = try XCTUnwrap(firstSeen["waterjet"])
        XCTAssertEqual(waterjet.snapshot.age, 0)
        XCTAssertEqual(waterjet.tick, 8, "golden_touch covers the 9 cells to the far wall at 2 per tick")
        XCTAssertEqual(waterjet.snapshot.cell, CellPosition(x: -6, y: 0))
        XCTAssertEqual(ids["golden_touch"]?.count, 1, "later carrier bounces release nothing")
        XCTAssertEqual(ids["waterjet"]?.count, 1)
    }

    // MARK: - Determinism

    func testNestedChainReplaysBitIdentically() throws {
        func replay() throws -> (snapshots: [SimulationSnapshot], sawBomb: Bool) {
            var sim = Simulation(seed: 5)
            for x in -10...160 {
                sim.set(.solid, at: CellPosition(x: x, y: 0))
            }
            var controller = makeController(["timer", "firebolt", "timer", "waterjet", "bomb"],
                                            manaRegenPerTick: 1, seed: 3)
            var snapshots: [SimulationSnapshot] = []
            var sawBomb = false
            for _ in 0..<200 {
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
        XCTAssertTrue(first.sawBomb, "the chain releases the bomb")
        XCTAssertEqual(first.snapshots.count, second.snapshots.count)
        for (index, (a, b)) in zip(first.snapshots, second.snapshots).enumerated() {
            XCTAssertEqual(a.projectiles, b.projectiles, "projectiles at tick \(index + 1)")
            XCTAssertEqual(a.digest, b.digest, "digest at tick \(index + 1)")
            XCTAssertEqual(a, b, "snapshot at tick \(index + 1)")
        }

        var nested = makeController(["timer", "firebolt", "timer", "waterjet", "bomb"],
                                    manaRegenPerTick: 1, spreadDegrees: 10, seed: 5)
        var control = makeController(["timer", "firebolt", "bomb"],
                                     manaRegenPerTick: 1, spreadDegrees: 10, seed: 5)
        XCTAssertEqual(runSequence(&nested).first?.blueprint.nestedPayloads,
                       [PayloadLink(trigger: .afterTicks(60), blueprintId: "bomb")])
        _ = runSequence(&control)
        XCTAssertEqual(nested.rng, control.rng, "the chain draws nothing beyond the carrier's spread")

        var otherSeed = makeController(["timer", "firebolt", "timer", "waterjet", "bomb"],
                                       manaRegenPerTick: 1, spreadDegrees: 10, seed: 6)
        _ = runSequence(&otherSeed)
        XCTAssertNotEqual(otherSeed.rng, nested.rng)
    }
}

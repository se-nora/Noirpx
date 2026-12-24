import XCTest
@testable import SimulationCore

/// A stat modifier in the gap before a payload applies to that payload, at
/// every hop of the chain, in slot order, and is paid at the carrier's fire.
final class PayloadStatModifierTests: XCTestCase {

    private typealias Controller = WandController

    // MARK: - Helpers

    private func blueprint(_ id: String) -> ProjectileBlueprint {
        RecipeRegistry.blueprintById[id]!
    }

    /// The registry blueprint `id` with the given fields replaced. The registry
    /// modifiers cost and cool nothing, so the charging tests need their own.
    private func synthetic(_ id: String, manaCost: UInt8 = 0, cooldownTicks: UInt16 = 0,
                           speed: ProjectileSpeed? = nil, maxRange: Int? = nil,
                           flags: ProjectileBlueprint.Flags = []) -> ProjectileBlueprint {
        let base = blueprint(id)
        return ProjectileBlueprint(
            id: base.id,
            name: base.name,
            primaryMaterial: base.primaryMaterial,
            secondaryMaterial: base.secondaryMaterial,
            maxRange: maxRange ?? base.maxRange,
            budgetPerTick: base.budgetPerTick,
            cooldownTicks: cooldownTicks,
            manaCost: manaCost,
            flags: base.flags.union(flags),
            footprint: base.footprint,
            gravityFactor: base.gravityFactor,
            speed: speed ?? base.speed,
            damageType: base.damageType,
            damageBonus: base.damageBonus
        )
    }

    private func makeController(_ spells: [ProjectileBlueprint],
                                startingMana: UInt8 = 100,
                                spreadDegrees: Int = 0,
                                flags: WandPartFlags = []) -> Controller {
        let wand = Wand(slots: spells.map { Spell(blueprint: $0) },
                        capacity: spells.count,
                        manaMax: 255, manaRegenPerTick: 0,
                        spreadDegrees: spreadDegrees, flags: flags)
        return Controller(wand: wand,
                          manaPool: ManaPool(maximum: 255, regenerationPerTick: 0, startingMana: startingMana),
                          seed: 1, wandIndex: 0)
    }

    private func makeController(_ ids: [String], startingMana: UInt8 = 100,
                                spreadDegrees: Int = 0) -> Controller {
        makeController(ids.map(blueprint), startingMana: startingMana, spreadDegrees: spreadDegrees)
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

    /// Starts a sequence headed by a trigger and ticks through the carrier's fire.
    private func fireCarrier(_ controller: inout Controller,
                             file: StaticString = #filePath, line: UInt = #line) throws -> Controller.PendingCast {
        XCTAssertEqual(controller.tryStartCast(), .started, file: file, line: line)
        XCTAssertTrue(controller.tick().isEmpty, "tick 1 queues the trigger", file: file, line: line)
        return try XCTUnwrap(controller.tick().first, file: file, line: line)
    }

    private func mana(_ controller: Controller) -> Int {
        Int(controller.manaPool.current)
    }

    private func cooldowns(_ controller: Controller) -> [UInt16] {
        controller.wand.slots.map { $0?.cooldownRemaining ?? 0 }
    }

    /// Fires `carrier` along +x into a wall and returns the first `payloadId` entity it releases.
    private func release(_ carrier: ProjectileBlueprint, awaiting payloadId: String,
                         file: StaticString = #filePath, line: UInt = #line) throws -> ProjectileEntity {
        var sim = Simulation(seed: 1)
        for x in [10, 30] {
            for y in -6...6 {
                sim.set(.solid, at: CellPosition(x: x, y: y))
            }
        }
        _ = sim.spawnProjectile(blueprint: carrier, origin: CellPosition(x: 0, y: 0),
                                target: CellPosition(x: 100, y: 0))
        for _ in 0..<60 {
            try sim.advance()
            if let payload = sim.projectiles.first(where: { $0.blueprintId == payloadId }) {
                return payload
            }
        }
        return try XCTUnwrap(nil, "\(payloadId) is never released", file: file, line: line)
    }

    // MARK: - Applied values

    func testEveryStatModifierAppliesToTheReleasedPayload() throws {
        var control = makeController(["trigger", "firebolt", "ice_shard"])
        let controlCast = try fireCarrier(&control)
        for modifier in StatModifier.allCases {
            var controller = makeController(["trigger", "firebolt", modifier.rawValue, "ice_shard"])
            let cast = try fireCarrier(&controller)
            var expectedCarrier = controlCast.blueprint
            expectedCarrier.payloadModifiers = [modifier]
            XCTAssertEqual(cast.blueprint, expectedCarrier, "\(modifier): the carrier is unchanged")

            let expected = modifier.apply(to: blueprint("ice_shard"))
            let payload = try release(cast.blueprint, awaiting: "ice_shard")
            XCTAssertEqual(payload.maxSpeed, expected.speed, "\(modifier)")
            XCTAssertEqual(payload.damageBonus, expected.damageBonus, "\(modifier)")
            XCTAssertEqual(payload.velocity, FixedPoint(x: Int32(expected.speed), y: 0), "\(modifier)")
        }
    }

    func testStatModifierRules() {
        let ranged = synthetic("firebolt", maxRange: 10)
        XCTAssertEqual(StatModifier.speedUp.apply(to: ranged).maxRange, 8)
        XCTAssertEqual(StatModifier.speedUp.apply(to: synthetic("firebolt", maxRange: 1)).maxRange, 1)
        XCTAssertEqual(StatModifier.speedUp.apply(to: synthetic("firebolt", speed: 40_000)).speed,
                       ProjectileSpeed.max)
        let heavy = StatModifier.heavyShot.apply(to: ranged)
        XCTAssertEqual(heavy.recoil, ranged.recoil + 8)
        XCTAssertEqual(heavy.damageBonus, ranged.damageBonus + 10)
        XCTAssertEqual(StatModifier.damagePlus.apply(to: ranged).damageBonus, ranged.damageBonus + 5)

        let odd = synthetic("firebolt", speed: 257)
        XCTAssertEqual(StatModifier.heavyShot.apply(to: StatModifier.speedUp.apply(to: odd)).speed, 385)
        XCTAssertEqual(StatModifier.speedUp.apply(to: StatModifier.heavyShot.apply(to: odd)).speed, 384)
    }

    func testSecondHopModifierChangesOnlyThatPayload() throws {
        var controller = makeController(["trigger", "firebolt", "trigger", "ice_shard",
                                         "damage_plus", "waterjet"])
        let cast = try fireCarrier(&controller)
        XCTAssertEqual(cast.blueprint.payloadModifiers, [])
        XCTAssertEqual(cast.blueprint.nestedPayloads,
                       [PayloadLink(trigger: .onImpact, blueprintId: "waterjet", modifiers: [.damagePlus])])

        let first = try release(cast.blueprint, awaiting: "ice_shard")
        XCTAssertEqual(first.damageBonus, blueprint("ice_shard").damageBonus)
        XCTAssertEqual(first.maxSpeed, blueprint("ice_shard").speed)
        let second = try release(cast.blueprint, awaiting: "waterjet")
        XCTAssertEqual(second.damageBonus, blueprint("waterjet").damageBonus + 5)
    }

    func testStackedModifiersApplyInSlotOrderOnRelease() throws {
        let heavyShots = Array(repeating: "heavy_shot", count: 4)
        let orders: [(gap: [String], speed: ProjectileSpeed)] = [
            (heavyShots + ["speed_up"], 242),
            (["speed_up"] + heavyShots, 243)
        ]
        for (gap, speed) in orders {
            var controller = makeController(["trigger", "firebolt"] + gap + ["lava_lob"])
            let cast = try fireCarrier(&controller)
            XCTAssertEqual(mana(controller), 70, "\(gap)")
            XCTAssertEqual(cast.blueprint.speed, 256, "\(gap): the carrier keeps its speed")
            XCTAssertEqual(cast.blueprint.damageBonus, blueprint("firebolt").damageBonus, "\(gap)")

            let payload = try release(cast.blueprint, awaiting: "lava_lob")
            XCTAssertEqual(payload.maxSpeed, speed, "\(gap)")
            XCTAssertEqual(payload.damageBonus, blueprint("lava_lob").damageBonus + 40, "\(gap)")
        }
    }

    func testCopiesAndBouncingCarrierReleaseOnceModifiedPayloads() throws {
        var controller = makeController(["trigger", "multicast", "firebolt", "damage_plus", "ice_shard"])
        let casts = runSequence(&controller)
        XCTAssertEqual(casts.count, 3)
        for cast in casts {
            XCTAssertEqual(cast.blueprint.payloadModifiers, [.damagePlus])
            let payload = try release(cast.blueprint, awaiting: "ice_shard")
            XCTAssertEqual(payload.damageBonus, blueprint("ice_shard").damageBonus + 5)
        }

        var carrier = synthetic("firebolt", flags: .bounce)
        carrier.payloadTrigger = .onImpact
        carrier.payloadBlueprintId = "ice_shard"
        carrier.payloadModifiers = [.damagePlus]
        var sim = Simulation(seed: 1)
        sim.set(.solid, at: CellPosition(x: 3, y: 0))
        sim.set(.solid, at: CellPosition(x: -6, y: 0))
        _ = sim.spawnProjectile(blueprint: carrier, origin: CellPosition(x: 0, y: 0),
                                target: CellPosition(x: 10, y: 0))
        var bonuses: [UInt64: Int] = [:]
        for _ in 0..<40 {
            try sim.advance()
            for payload in sim.projectiles where payload.blueprintId == "ice_shard" {
                bonuses[payload.id] = payload.damageBonus
            }
        }
        XCTAssertEqual(Array(bonuses.values), [blueprint("ice_shard").damageBonus + 5])
    }

    // MARK: - Charging

    func testGapModifiersAreChargedOnceAtTheCarriersFire() throws {
        let spells = [blueprint("trigger"), blueprint("firebolt"),
                      synthetic("trigger", manaCost: 3, cooldownTicks: 11),
                      synthetic("damage_plus", manaCost: 5, cooldownTicks: 12),
                      synthetic("timer", manaCost: 7, cooldownTicks: 13),
                      blueprint("ice_shard")]
        let cooled: [UInt16] = [0, blueprint("firebolt").cooldownTicks, 11, 12, 13,
                                blueprint("ice_shard").cooldownTicks]

        var paying = makeController(spells)
        XCTAssertEqual(try fireCarrier(&paying).blueprint.payloadModifiers, [.damagePlus])
        XCTAssertEqual(mana(paying), 100 - 10 - 3 - 5 - 7 - 10)
        XCTAssertEqual(cooldowns(paying), cooled)

        var free = makeController(spells, flags: .manaFree)
        XCTAssertEqual(try fireCarrier(&free).blueprint.payloadModifiers, [.damagePlus])
        XCTAssertEqual(mana(free), 100)
        XCTAssertEqual(cooldowns(free), cooled)

        var efficient = makeController(spells)
        efficient.perkValues = WandPerkValues(spellEfficiency: true, quickHands: false)
        _ = try fireCarrier(&efficient)
        XCTAssertEqual(mana(efficient), 100 - 8 - 3 - 4 - 6 - 8, "each slot's cost is reduced on its own")
    }

    func testUnattachedFirstHopSpendsNothingForItsGap() throws {
        let modifier = synthetic("damage_plus", manaCost: 5, cooldownTicks: 12)
        let spells = [blueprint("trigger"), blueprint("firebolt"), modifier, blueprint("ice_shard")]

        var cooling = makeController(spells)
        cooling.wand.slots[3]?.cooldownRemaining = 50
        XCTAssertNil(try fireCarrier(&cooling).blueprint.payloadBlueprintId)
        XCTAssertEqual(mana(cooling), 90)
        XCTAssertEqual(cooldowns(cooling)[2], 0)
        _ = cooling.tick()
        XCTAssertEqual(mana(cooling), 85, "the ordinary step charges the modifier")

        var short = makeController(spells, startingMana: 24)
        XCTAssertNil(try fireCarrier(&short).blueprint.payloadBlueprintId)
        XCTAssertEqual(mana(short), 14)
        XCTAssertEqual(cooldowns(short)[2], 0)
        _ = short.tick()
        _ = short.tick()
        XCTAssertEqual(mana(short), 9, "the modifier is charged once, the payload is unaffordable")

        var exact = makeController(spells, startingMana: 25)
        XCTAssertEqual(try fireCarrier(&exact).blueprint.payloadBlueprintId, "ice_shard")
        XCTAssertEqual(mana(exact), 0)
    }

    func testUnattachedSecondHopSpendsNothingForItsGap() throws {
        let spells = [blueprint("trigger"), blueprint("firebolt"),
                      synthetic("trigger", manaCost: 3, cooldownTicks: 11), blueprint("ice_shard"),
                      synthetic("damage_plus", manaCost: 5, cooldownTicks: 12), blueprint("waterjet")]

        var cooling = makeController(spells)
        cooling.wand.slots[5]?.cooldownRemaining = 50
        let coolingCast = try fireCarrier(&cooling)
        XCTAssertEqual(coolingCast.blueprint.payloadBlueprintId, "ice_shard")
        XCTAssertEqual(coolingCast.blueprint.nestedPayloads, [])
        XCTAssertEqual(mana(cooling), 100 - 10 - 3 - 10)
        XCTAssertEqual(cooldowns(cooling)[4], 0)
        XCTAssertTrue(cooling.tick().isEmpty, "the ordinary step queues the gap modifier")
        XCTAssertEqual(mana(cooling), 100 - 10 - 3 - 10 - 5)
        XCTAssertEqual(cooldowns(cooling)[4], 12)
        XCTAssertTrue(cooling.tick().isEmpty, "the cooling waterjet is skipped")
        XCTAssertTrue(cooling.tick().isEmpty)
        XCTAssertTrue(cooling.isIdle, "sequence ends")
        XCTAssertEqual(mana(cooling), 100 - 10 - 3 - 10 - 5, "charged once")
        XCTAssertEqual(cooldowns(cooling)[4], 10, "not reset")

        var short = makeController(spells, startingMana: 35)
        XCTAssertEqual(try fireCarrier(&short).blueprint.nestedPayloads, [])
        XCTAssertEqual(mana(short), 12)
        XCTAssertEqual(cooldowns(short)[4], 0)
        XCTAssertTrue(short.tick().isEmpty, "the ordinary step queues the gap modifier")
        XCTAssertEqual(mana(short), 7)
        XCTAssertEqual(cooldowns(short)[4], 12)
        XCTAssertTrue(short.tick().isEmpty, "the waterjet is unaffordable")
        XCTAssertTrue(short.tick().isEmpty)
        XCTAssertTrue(short.isIdle, "sequence ends")
        XCTAssertEqual(mana(short), 7, "charged once")
        XCTAssertEqual(cooldowns(short)[4], 10, "not reset")

        var exact = makeController(spells, startingMana: 36)
        XCTAssertEqual(try fireCarrier(&exact).blueprint.nestedPayloads,
                       [PayloadLink(trigger: .onImpact, blueprintId: "waterjet", modifiers: [.damagePlus])])
        XCTAssertEqual(mana(exact), 0)
    }

    func testGapCostsAboveTheManaRangeDoNotAttach() throws {
        let costly = synthetic("damage_plus", manaCost: 255)
        var controller = makeController([blueprint("trigger"), blueprint("firebolt"), costly, costly,
                                         blueprint("ice_shard")], startingMana: 255)
        XCTAssertNil(try fireCarrier(&controller).blueprint.payloadBlueprintId)
        XCTAssertEqual(mana(controller), 245)
    }

    func testCoolingStatModifierIsIgnored() throws {
        var controller = makeController([blueprint("trigger"), blueprint("firebolt"),
                                         synthetic("damage_plus", manaCost: 5, cooldownTicks: 12),
                                         blueprint("ice_shard")])
        controller.wand.slots[2]?.cooldownRemaining = 50
        let cast = try fireCarrier(&controller)
        XCTAssertEqual(cast.blueprint.payloadBlueprintId, "ice_shard")
        XCTAssertEqual(cast.blueprint.payloadModifiers, [])
        XCTAssertEqual(mana(controller), 80)
        XCTAssertEqual(cooldowns(controller)[2], 48, "not reset")
    }

    func testCoolingGapTriggerIsNotHonoured() throws {
        let trigger = synthetic("trigger", manaCost: 3, cooldownTicks: 11)
        let timer = synthetic("timer", manaCost: 7, cooldownTicks: 13)

        var alone = makeController([blueprint("trigger"), blueprint("firebolt"), trigger,
                                    blueprint("ice_shard"), blueprint("waterjet")])
        alone.wand.slots[2]?.cooldownRemaining = 50
        let plain = try fireCarrier(&alone)
        XCTAssertEqual(plain.blueprint.payloadBlueprintId, "ice_shard")
        XCTAssertEqual(plain.blueprint.nestedPayloads, [])
        XCTAssertEqual(mana(alone), 80)
        XCTAssertEqual(cooldowns(alone)[2], 48, "not reset")

        var both = makeController([blueprint("trigger"), blueprint("firebolt"), trigger, timer,
                                   blueprint("ice_shard"), blueprint("waterjet")])
        both.wand.slots[3]?.cooldownRemaining = 50
        XCTAssertEqual(try fireCarrier(&both).blueprint.nestedPayloads,
                       [PayloadLink(trigger: .onImpact, blueprintId: "waterjet")])
        XCTAssertEqual(mana(both), 100 - 10 - 3 - 10 - 8)
        XCTAssertEqual(cooldowns(both)[3], 48, "not reset")
    }

    func testCopyModifiersAndDrawManyInAGapAreInert() throws {
        let inert = ["multicast", "double_cast", "divide_by", "draw_many"].map {
            synthetic($0, manaCost: 9, cooldownTicks: 9)
        }
        var controller = makeController([blueprint("trigger"), blueprint("firebolt")] + inert
                                            + [blueprint("ice_shard")], spreadDegrees: 10)
        var control = makeController(["trigger", "firebolt", "ice_shard"], spreadDegrees: 10)
        let casts = runSequence(&controller)
        XCTAssertEqual(casts.map(\.blueprint), runSequence(&control).map(\.blueprint))
        XCTAssertEqual(casts.count, 1)
        XCTAssertEqual(mana(controller), 80)
        XCTAssertEqual(Array(cooldowns(controller)[2...5]), [0, 0, 0, 0])
        XCTAssertEqual(controller.rng, control.rng)
        XCTAssertTrue(controller.modifierQueue.isEmpty)
        XCTAssertTrue(controller.pendingAimOffsets.isEmpty)
    }

    func testChainInsideADrawManyWindowChargesEachSlotOnce() {
        var controller = makeController([blueprint("trigger"), blueprint("draw_many"), blueprint("firebolt"),
                                         synthetic("damage_plus", manaCost: 5), blueprint("ice_shard")])
        let casts = runSequence(&controller)
        XCTAssertEqual(casts.map(\.blueprint.payloadModifiers), [[.damagePlus]])
        XCTAssertEqual(mana(controller), 100 - 10 - 5 - 10)
        XCTAssertTrue(controller.modifierQueue.isEmpty)
    }

    func testChainCastChainChargesEachSlotOnce() {
        var controller = makeController([blueprint("firebolt"), blueprint("trigger"), blueprint("waterjet"),
                                         synthetic("damage_plus", manaCost: 5), blueprint("ice_shard")],
                                        flags: .chainCast)
        let casts = runSequence(&controller)
        XCTAssertEqual(casts.map(\.blueprint.id), ["firebolt", "waterjet"])
        XCTAssertEqual(casts.map(\.blueprint.payloadModifiers), [[], [.damagePlus]])
        XCTAssertEqual(mana(controller), 100 - 10 - 8 - 5 - 10)
        XCTAssertTrue(controller.modifierQueue.isEmpty)
    }
}

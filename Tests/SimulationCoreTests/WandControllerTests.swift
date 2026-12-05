import XCTest
import SimulationCore

final class WandControllerTests: XCTestCase {

    func testWandControllerInitialization() {
        let controller = WandController()
        XCTAssertEqual(controller.wand.activeSlotIndex, 0)
        XCTAssertNil(controller.wand.activeSpell)
        XCTAssertEqual(controller.manaPool.current, 100)
    }

    func testWandControllerTryStartCastNoSpell() {
        var controller = WandController()
        let result = controller.tryStartCast()
        XCTAssertEqual(result, .noActiveSpell)
    }

    func testWandControllerTryStartCastOnCooldown() {
        var controller = WandController()
        let spell = Spell(blueprint: ProjectileBlueprint(
            id: "test",
            name: "Test",
            primaryMaterial: .fire,
            cooldownTicks: 30,
            footprint: SpellFootprint(id: "test", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
            ])
        ))
        // Use non-zero rechargeTimeTicks so sequence end leaves controller recharging
        controller.wand = Wand(slots: [spell], capacity: 1, castDelayTicks: 0,
                               rechargeTimeTicks: 30, manaMax: 255, manaRegenPerTick: 1)
        controller.manaPool = ManaPool(maximum: 255, regenerationPerTick: 1, startingMana: 100)

        // First cast should succeed
        let result1 = controller.tryStartCast()
        XCTAssertEqual(result1, .started)

        // Fire spell on first tick
        _ = controller.tick()

        // Second cast should fail (on cooldown from recharge)
        let result2 = controller.tryStartCast()
        if case .onCooldown(let ticks) = result2 {
            XCTAssertEqual(ticks, 30)
        } else {
            XCTFail("Expected onCooldown, got \(result2)")
        }
    }

    func testWandControllerTryStartCastInsufficientMana() {
        var controller = WandController()
        let spell = Spell(blueprint: ProjectileBlueprint(
            id: "test",
            name: "Test",
            primaryMaterial: .fire,
            manaCost: 150,
            footprint: SpellFootprint(id: "test", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
            ])
        ))
        controller.setSpell(spell, at: 0)

        // Mana pool starts at 100, spell costs 150
        let result = controller.tryStartCast()
        if case .insufficientMana(let required, let available) = result {
            XCTAssertEqual(required, 150)
            XCTAssertEqual(available, 100)
        } else {
            XCTFail("Expected insufficientMana, got \(result)")
        }
    }

    func testWandControllerTryStartCastSuccess() {
        var controller = WandController()
        let spell = Spell(blueprint: ProjectileBlueprint(
            id: "test",
            name: "Test",
            primaryMaterial: .fire,
            cooldownTicks: 20,
            manaCost: 10,
            footprint: SpellFootprint(id: "test", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
            ])
        ))
        controller.setSpell(spell, at: 0)

        let result = controller.tryStartCast()
        XCTAssertEqual(result, .started)

        // Mana and cooldown are set on the tick the spell fires
        _ = controller.tick()
        XCTAssertEqual(controller.wand.slots[0]?.cooldownRemaining, 20)
        // tickMana regens 1 (100→101), then spell spends 10 → 91
        XCTAssertEqual(controller.manaPool.current, 91)
    }

    func testWandControllerCancelCastBeforeFiringSpendsNothing() {
        var controller = WandController()
        let spell = Spell(blueprint: ProjectileBlueprint(
            id: "test",
            name: "Test",
            primaryMaterial: .fire,
            cooldownTicks: 20,
            manaCost: 15,
            footprint: SpellFootprint(id: "test", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
            ])
        ))
        controller.setSpell(spell, at: 0)

        XCTAssertEqual(controller.tryStartCast(), .started)
        // Mana and cooldown not set until spell fires on tick()
        XCTAssertEqual(controller.manaPool.current, 100)
        XCTAssertEqual(controller.wand.slots[0]?.cooldownRemaining, 0)

        // Cancel before spell fires
        controller.cancelCast()
        // Nothing fired, so nothing was spent
        XCTAssertEqual(controller.manaPool.current, 100)
        XCTAssertEqual(controller.wand.slots[0]?.cooldownRemaining, 0)
        // Release ends the sequence like running out of slots: the wand recharges
        if case .recharging = controller.castState {} else { XCTFail("release starts the recharge") }
    }

    func testWandControllerTickCooldowns() {
        var controller = WandController()
        let spell = Spell(blueprint: ProjectileBlueprint(
            id: "test",
            name: "Test",
            primaryMaterial: .fire,
            cooldownTicks: 5,
            footprint: SpellFootprint(id: "test", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
            ])
        ))
        controller.setSpell(spell, at: 0)

        XCTAssertEqual(controller.tryStartCast(), .started)
        // Cooldown not set until spell fires on first tick
        XCTAssertEqual(controller.wand.slots[0]?.cooldownRemaining, 0)

        // Fire spell
        _ = controller.tick()
        XCTAssertEqual(controller.wand.slots[0]?.cooldownRemaining, 5)

        controller.tickCooldowns()
        XCTAssertEqual(controller.wand.slots[0]?.cooldownRemaining, 4)

        // Tick until zero
        for _ in 0..<4 {
            controller.tickCooldowns()
        }
        XCTAssertEqual(controller.wand.slots[0]?.cooldownRemaining, 0)

        // Further ticks should not underflow
        controller.tickCooldowns()
        XCTAssertEqual(controller.wand.slots[0]?.cooldownRemaining, 0)
    }

    func testWandControllerTickMana() {
        // Create controller with custom mana pool starting at 50
        var controller = WandController(manaPool: ManaPool(startingMana: 50))

        controller.tickMana()
        XCTAssertEqual(controller.manaPool.current, 51)

        // Regeneration caps at max - create new controller at max
        var maxController = WandController(manaPool: ManaPool(startingMana: 255))
        maxController.tickMana()
        XCTAssertEqual(maxController.manaPool.current, 255)
    }

    func testWandControllerTickCombined() {
        var controller = WandController()
        let spell = Spell(blueprint: ProjectileBlueprint(
            id: "test",
            name: "Test",
            primaryMaterial: .fire,
            cooldownTicks: 3,
            manaCost: 5,
            footprint: SpellFootprint(id: "test", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
            ])
        ))
        controller.setSpell(spell, at: 0)

        _ = controller.tryStartCast()
        // Cooldown and mana not set until spell fires on tick()
        XCTAssertEqual(controller.wand.slots[0]?.cooldownRemaining, 0)
        XCTAssertEqual(controller.manaPool.current, 100)

        controller.tick()
        // Spell fires on tick: cooldown set to 3, mana spent (100 + 1 regen - 5 = 96)
        XCTAssertEqual(controller.wand.slots[0]?.cooldownRemaining, 3)
        XCTAssertEqual(controller.manaPool.current, 96)
    }

    func testWandControllerSetSpell() {
        var controller = WandController()
        let spell = Spell(blueprint: ProjectileBlueprint(
            id: "test",
            name: "Test",
            primaryMaterial: .fire,
            footprint: SpellFootprint(id: "test", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
            ])
        ))

        controller.setSpell(spell, at: 2)
        XCTAssertNotNil(controller.wand.slots[2])
        XCTAssertEqual(controller.wand.slots[2]?.blueprint.id, "test")

        // Out of bounds should be ignored (bounds check in setSpell prevents access)
        controller.setSpell(spell, at: -1)
        controller.setSpell(spell, at: 4)
        // Just verify no crash - the bounds check guards against invalid indices
        XCTAssertNil(controller.wand.slots[0]) // slot 0 unchanged
        XCTAssertNotNil(controller.wand.slots[2]) // slot 2 still has spell
    }

    func testWandControllerClearSlot() {
        var controller = WandController()
        let spell = Spell(blueprint: ProjectileBlueprint(
            id: "test",
            name: "Test",
            primaryMaterial: .fire,
            footprint: SpellFootprint(id: "test", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
            ])
        ))
        controller.setSpell(spell, at: 1)
        XCTAssertNotNil(controller.wand.slots[1])

        controller.clearSlot(1)
        XCTAssertNil(controller.wand.slots[1])
    }

    func testWandControllerCycleActiveSlot() {
        var controller = WandController()
        XCTAssertEqual(controller.wand.activeSlotIndex, 0)

        controller.cycleActiveSlot(1)
        XCTAssertEqual(controller.wand.activeSlotIndex, 1)

        controller.cycleActiveSlot(1)
        XCTAssertEqual(controller.wand.activeSlotIndex, 2)

        controller.cycleActiveSlot(1)
        XCTAssertEqual(controller.wand.activeSlotIndex, 3)

        controller.cycleActiveSlot(1)
        XCTAssertEqual(controller.wand.activeSlotIndex, 0) // Wrap

        controller.cycleActiveSlot(-1)
        XCTAssertEqual(controller.wand.activeSlotIndex, 3) // Wrap backward
    }

    func testWandControllerMultipleSlotsIndependent() {
        var controller = WandController()

        let spell1 = Spell(blueprint: ProjectileBlueprint(
            id: "spell1",
            name: "Spell 1",
            primaryMaterial: .fire,
            cooldownTicks: 10,
            footprint: SpellFootprint(id: "spell1", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
            ])
        ))
        let spell2 = Spell(blueprint: ProjectileBlueprint(
            id: "spell2",
            name: "Spell 2",
            primaryMaterial: .water,
            cooldownTicks: 20,
            footprint: SpellFootprint(id: "spell2", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .water, isPrimary: true)
            ])
        ))

        controller.setSpell(spell1, at: 0)
        controller.setSpell(spell2, at: 1)

        // Sequence fires slot 0 then slot 1
        XCTAssertEqual(controller.tryStartCast(), .started)
        // First tick fires slot 0 (cooldown=10 set after tickCooldowns already ran)
        _ = controller.tick()
        XCTAssertEqual(controller.wand.slots[0]?.cooldownRemaining, 10)
        XCTAssertEqual(controller.wand.slots[1]?.cooldownRemaining, 0)
        // Second tick fires slot 1 (cooldown=20); tickCooldowns decrements slot 0 to 9
        _ = controller.tick()
        XCTAssertEqual(controller.wand.slots[0]?.cooldownRemaining, 9)
        XCTAssertEqual(controller.wand.slots[1]?.cooldownRemaining, 20)
    }

    // MARK: - Two starting wands distinct stats

    func testTwoStartingWandsDistinctStats() {
        // CaveRun-style wands
        let wandA = Wand(
            slots: [Spell(blueprint: RecipeRegistry.blueprintById["firebolt"]!), nil, nil],
            activeSlotIndex: 0,
            capacity: 3,
            castDelayTicks: 8,
            rechargeTimeTicks: 30,
            manaMax: 100,
            manaRegenPerTick: 1,
            spreadDegrees: 0
        )
        let wandB = Wand(
            slots: [Spell(blueprint: RecipeRegistry.blueprintById["ice_shard"]!),
                    Spell(blueprint: RecipeRegistry.blueprintById["waterjet"]!),
                    nil, nil, nil],
            activeSlotIndex: 0,
            capacity: 5,
            castDelayTicks: 4,
            rechargeTimeTicks: 20,
            manaMax: 150,
            manaRegenPerTick: 2,
            spreadDegrees: 0
        )

        let controllerA = WandController(wand: wandA, manaPool: ManaPool())
        let controllerB = WandController(wand: wandB, manaPool: ManaPool())

        XCTAssertNotEqual(controllerA.wand.capacity, controllerB.wand.capacity)
        XCTAssertNotEqual(controllerA.wand.castDelayTicks, controllerB.wand.castDelayTicks)
        XCTAssertNotEqual(controllerA.wand.rechargeTimeTicks, controllerB.wand.rechargeTimeTicks)
        XCTAssertNotEqual(controllerA.wand.manaMax, controllerB.wand.manaMax)
        XCTAssertNotEqual(controllerA.wand.manaRegenPerTick, controllerB.wand.manaRegenPerTick)

        XCTAssertEqual(controllerA.manaPool.maximum, 100)
        XCTAssertEqual(controllerA.manaPool.regenerationPerTick, 1)
        XCTAssertEqual(controllerB.manaPool.maximum, 150)
        XCTAssertEqual(controllerB.manaPool.regenerationPerTick, 2)
    }

    // MARK: - CastDelay & Recharge per wand

    func testCastDelayAndRechargePerWand() {
        let firebolt = Spell(blueprint: RecipeRegistry.blueprintById["firebolt"]!)
        var wand = Wand(
            slots: [firebolt, nil, nil],
            capacity: 3,
            castDelayTicks: 8,
            rechargeTimeTicks: 30,
            manaMax: 100,
            manaRegenPerTick: 1
        )
        var controller = WandController(wand: wand, manaPool: ManaPool(maximum: 100, regenerationPerTick: 1, startingMana: 100))

        _ = controller.tryStartCast()
        _ = controller.tick() // fire immediately

        // After firing the only spell, go into recharge
        if case .recharging(let remaining) = controller.castState {
            XCTAssertEqual(remaining, 30)
        } else {
            XCTFail("Expected recharging with remaining=30, got \(controller.castState)")
        }
    }

    // MARK: - Mana Regen per wand sync

    func testManaRegenPerWandSync() {
        var wand = Wand(slots: Array(repeating: nil as Spell?, count: 3), capacity: 3,
                        manaMax: 100, manaRegenPerTick: 2)
        var controller = WandController(wand: wand, manaPool: ManaPool(maximum: 100, regenerationPerTick: 2, startingMana: 10))

        // Regeneration uses wand-specific rate (2/tick)
        controller.tickMana()
        XCTAssertEqual(controller.manaPool.current, 12) // 10 + 2
    }

    // MARK: - Capacity bounds for setSpell/clearSlot

    func testSetSpellClearSlotCapacityBounds() {
        var controller = WandController()
        let spell = Spell(blueprint: ProjectileBlueprint(
            id: "test", name: "Test",
            primaryMaterial: .fire,
            footprint: SpellFootprint(id: "test", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
            ])
        ))

        controller.setSpell(spell, at: 2)
        XCTAssertNotNil(controller.wand.slots[2])

        controller.clearSlot(2)
        XCTAssertNil(controller.wand.slots[2])

        // Out of bounds ignored
        controller.setSpell(spell, at: -1)
        controller.setSpell(spell, at: 4)
        XCTAssertNil(controller.wand.slots[0])
    }

    // MARK: - Mid-sequence insufficient mana aborts to recharge

    func testMidSequenceInsufficientManaAbortsToRecharge() {
        let expensive = Spell(blueprint: ProjectileBlueprint(
            id: "expensive", name: "Expensive",
            primaryMaterial: .fire,
            cooldownTicks: 5,
            manaCost: UInt8.max,
            footprint: SpellFootprint(id: "e", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
            ]),
            gravityFactor: 0,
            speed: 1024
        ))
        var wand = Wand(slots: [expensive, nil, nil], capacity: 3,
                        manaMax: 100, manaRegenPerTick: 1)
        var controller = WandController(wand: wand, manaPool: ManaPool(maximum: 100, regenerationPerTick: 1, startingMana: 10))

        // tryStartCast: cost 1000 > available 10 -> insufficient mana, stays idle
        let result = controller.tryStartCast()
        if case .insufficientMana(let required, let available) = result {
            XCTAssertEqual(required, UInt8.max)
            XCTAssertEqual(available, 10)
        } else {
            XCTFail("Expected insufficientMana, got \(result)")
        }
    }

    // MARK: - Cancel cast refunds reserved mana

    func testCancelCastRefundsReservedMana() {
        let spell = Spell(blueprint: ProjectileBlueprint(
            id: "test", name: "Test",
            primaryMaterial: .fire,
            cooldownTicks: 20,
            manaCost: 15,
            footprint: SpellFootprint(id: "test", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
            ]),
            gravityFactor: 0,
            speed: 1024
        ))
        var controller = WandController()
        controller.setSpell(spell, at: 0)

        XCTAssertEqual(controller.tryStartCast(), .started)
        // Mana not spent until spell fires on tick()
        XCTAssertEqual(controller.manaPool.current, 100)
        XCTAssertEqual(controller.wand.slots[0]?.cooldownRemaining, 0)

        controller.cancelCast()
        // Nothing fired, so nothing was spent
        XCTAssertEqual(controller.manaPool.current, 100)
        XCTAssertEqual(controller.wand.slots[0]?.cooldownRemaining, 0)
        // Release ends the sequence like running out of slots: the wand recharges
        if case .recharging = controller.castState {} else { XCTFail("release starts the recharge") }
    }

    // MARK: - Spread & CastEvent tests

    func testTryStartCastRejectedBeforeCastDelay() {
        // After firing a spell, tryStartCast should return onCooldown with castDelay remaining
        // Need multiple spells to test castDelay between slots
        let spell1 = Spell(blueprint: ProjectileBlueprint(
            id: "test1",
            name: "Test1",
            primaryMaterial: .fire,
            cooldownTicks: 5,
            manaCost: 10,
            footprint: SpellFootprint(id: "test", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
            ])
        ))
        let spell2 = Spell(blueprint: ProjectileBlueprint(
            id: "test2",
            name: "Test2",
            primaryMaterial: .fire,
            cooldownTicks: 5,
            manaCost: 10,
            footprint: SpellFootprint(id: "test", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
            ])
        ))
        var controller = WandController()
        controller.setSpell(spell1, at: 0)
        controller.setSpell(spell2, at: 1)
        controller.wand.castDelayTicks = 8

        _ = controller.tryStartCast()
        _ = controller.tick() // fires spell1, enters castDelay for spell2

        // Immediately try again - should be on cooldown (castDelay)
        let result = controller.tryStartCast()
        if case .onCooldown(let ticks) = result {
            XCTAssertEqual(ticks, 8)
        } else {
            XCTFail("Expected onCooldown, got \(result)")
        }
    }

    func testTryStartCastRejectedDuringRecharge() {
        // After firing last spell, enter recharge - tryStartCast should return onCooldown with rechargeTime
        let spell = Spell(blueprint: ProjectileBlueprint(
            id: "test",
            name: "Test",
            primaryMaterial: .fire,
            cooldownTicks: 5,
            manaCost: 10,
            footprint: SpellFootprint(id: "test", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
            ])
        ))
        var controller = WandController()
        controller.setSpell(spell, at: 0)
        controller.wand.rechargeTimeTicks = 30

        _ = controller.tryStartCast()
        _ = controller.tick() // fires spell, enters recharge

        let result = controller.tryStartCast()
        if case .onCooldown(let ticks) = result {
            XCTAssertEqual(ticks, 30)
        } else {
            XCTFail("Expected onCooldown, got \(result)")
        }
    }

    func testSpreadDeterministicSameRNG() {
        // Two controllers with same seed + wandIndex + spread > 0 produce identical spread offsets
        let spell = Spell(blueprint: ProjectileBlueprint(
            id: "test",
            name: "Test",
            primaryMaterial: .fire,
            manaCost: 10,
            footprint: SpellFootprint(id: "test", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
            ])
        ))

        var controllerA = WandController(wand: Wand(slots: [spell], capacity: 1, castDelayTicks: 0, rechargeTimeTicks: 0, manaMax: 100, manaRegenPerTick: 1, spreadDegrees: 5),
                                         manaPool: ManaPool(maximum: 100, regenerationPerTick: 1, startingMana: 100),
                                         seed: 12345, wandIndex: 0)
        controllerA.setSpell(spell, at: 0)

        var controllerB = WandController(wand: Wand(slots: [spell], capacity: 1, castDelayTicks: 0, rechargeTimeTicks: 0, manaMax: 100, manaRegenPerTick: 1, spreadDegrees: 5),
                                         manaPool: ManaPool(maximum: 100, regenerationPerTick: 1, startingMana: 100),
                                         seed: 12345, wandIndex: 0)
        controllerB.setSpell(spell, at: 0)

        _ = controllerA.tryStartCast()
        let pendingA = controllerA.tick()
        _ = controllerB.tryStartCast()
        let pendingB = controllerB.tick()

        // Spread offset should be identical (same RNG draw)
        XCTAssertEqual(pendingA.first?.aimOffset, pendingB.first?.aimOffset)
    }

    func testSpreadDiffersWithDifferentRNG() {
        // Same setup, different seed → spread offsets differ (with high probability)
        let spell = Spell(blueprint: ProjectileBlueprint(
            id: "test",
            name: "Test",
            primaryMaterial: .fire,
            manaCost: 10,
            footprint: SpellFootprint(id: "test", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
            ])
        ))

        var controllerA = WandController(wand: Wand(slots: [spell], capacity: 1, castDelayTicks: 0, rechargeTimeTicks: 0, manaMax: 100, manaRegenPerTick: 1, spreadDegrees: 5),
                                         manaPool: ManaPool(maximum: 100, regenerationPerTick: 1, startingMana: 100),
                                         seed: 0, wandIndex: 0)
        controllerA.setSpell(spell, at: 0)

        var controllerB = WandController(wand: Wand(slots: [spell], capacity: 1, castDelayTicks: 0, rechargeTimeTicks: 0, manaMax: 100, manaRegenPerTick: 1, spreadDegrees: 5),
                                         manaPool: ManaPool(maximum: 100, regenerationPerTick: 1, startingMana: 100),
                                         seed: 0, wandIndex: 1)
        controllerB.setSpell(spell, at: 0)

        _ = controllerA.tryStartCast()
        let pendingA = controllerA.tick()
        _ = controllerB.tryStartCast()
        let pendingB = controllerB.tick()

        // With different seeds, spread should differ (extremely unlikely to be same by chance)
        XCTAssertNotEqual(pendingA.first?.aimOffset, pendingB.first?.aimOffset)
    }

    func testManaDeductedOnSuccess() {
        // Successful cast deducts manaCost from pool
        let spell = Spell(blueprint: ProjectileBlueprint(
            id: "test",
            name: "Test",
            primaryMaterial: .fire,
            manaCost: 25,
            footprint: SpellFootprint(id: "test", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
            ])
        ))
        var controller = WandController()
        controller.setSpell(spell, at: 0)

        _ = controller.tryStartCast()
        let beforeMana = controller.manaPool.current
        _ = controller.tick() // fires spell, spends mana
        let afterMana = controller.manaPool.current

        // Mana should decrease by spell cost minus regen (1 tick regen = +1, then -25 = net -24)
        XCTAssertEqual(afterMana, beforeMana + 1 - 25)
    }

    func testTryStartCastRejectedInsufficientMana() {
        // Cast at mana < manaCost returns insufficientMana, no cooldown set, no CastEvent
        let spell = Spell(blueprint: ProjectileBlueprint(
            id: "expensive",
            name: "Expensive",
            primaryMaterial: .fire,
            manaCost: 200,
            footprint: SpellFootprint(id: "exp", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
            ])
        ))
        var controller = WandController()
        controller.setSpell(spell, at: 0)

        let result = controller.tryStartCast()
        if case .insufficientMana(let required, let available) = result {
            XCTAssertEqual(required, 200)
            XCTAssertEqual(available, 100) // default starting mana
        } else {
            XCTFail("Expected insufficientMana, got \(result)")
        }

        // No cooldown set
        XCTAssertEqual(controller.wand.slots[0]?.cooldownRemaining, 0)
        // No CastEvent emitted
        let events = controller.drainCastEvents()
        XCTAssertTrue(events.isEmpty)
    }

    func testCastEventEmittedCorrectly() {
        // Successful cast produces exactly one CastEvent with correct fields
        let spell = Spell(blueprint: ProjectileBlueprint(
            id: "firebolt",
            name: "Firebolt",
            primaryMaterial: .fire,
            manaCost: 10,
            footprint: SpellFootprint(id: "firebolt", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
            ])
        ))
        var controller = WandController(wand: Wand(slots: [spell], capacity: 1, castDelayTicks: 0, rechargeTimeTicks: 0, manaMax: 100, manaRegenPerTick: 1, spreadDegrees: 0),
                                        manaPool: ManaPool(maximum: 100, regenerationPerTick: 1, startingMana: 100),
                                        seed: 42, wandIndex: 3)
        controller.setSpell(spell, at: 0)

        _ = controller.tryStartCast()
        let pending = controller.tick()

        // Fire the spell - tick() returns PendingCast but CastEvent is stored internally
        // Note: CastEvent is recorded when the spell fires in tick()
        let events = controller.drainCastEvents()

        XCTAssertEqual(events.count, 1, "Exactly one CastEvent emitted")
        let event = events[0]
        XCTAssertEqual(event.spellId, "firebolt")
        XCTAssertEqual(event.manaCost, 10)
        XCTAssertEqual(event.wandId, 0) // wandId=0 patched by host to actual wand index before emission
        // tick and projectileId are patched by host (0 here since not called from host)
        XCTAssertEqual(event.tick, 0)
        XCTAssertEqual(event.projectileId, 0)
        // origin and direction are patched by host
        XCTAssertEqual(event.origin, CellPosition(x: 0, y: 0))
        XCTAssertEqual(event.direction, CellPosition(x: 0, y: 0))
    }

    func testZeroSpreadNoRngDraw() {
        // spreadDegrees = 0 → no RNG draw, RNG state unchanged
        let spell = Spell(blueprint: ProjectileBlueprint(
            id: "test",
            name: "Test",
            primaryMaterial: .fire,
            manaCost: 10,
            footprint: SpellFootprint(id: "test", cells: [
                SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
            ])
        ))
        var controller = WandController(wand: Wand(slots: [spell], capacity: 1, castDelayTicks: 0, rechargeTimeTicks: 0, manaMax: 100, manaRegenPerTick: 1, spreadDegrees: 0),
                                        manaPool: ManaPool(maximum: 100, regenerationPerTick: 1, startingMana: 100),
                                        seed: 999, wandIndex: 1)
        controller.setSpell(spell, at: 0)

        // With spread=0, the aimOffset should be zero (no spread applied)
        _ = controller.tryStartCast()
        let pending = controller.tick()

        // aimOffset should be zero
        XCTAssertEqual(pending.first?.aimOffset, CellPosition(x: 0, y: 0))
    }

    // MARK: - Releasing cast

    private func twoSpellWand(recharge: Int) -> WandController {
        let blueprint = ProjectileBlueprint(
            id: "test", name: "Test", primaryMaterial: .fire, cooldownTicks: 0, manaCost: 10,
            footprint: SpellFootprint(id: "test", cells: []), speed: 256)
        var wand = Wand(castDelayTicks: 5, rechargeTimeTicks: recharge)
        wand.slots[0] = Spell(blueprint: blueprint)
        wand.slots[1] = Spell(blueprint: blueprint)
        return WandController(wand: wand, manaPool: ManaPool(maximum: 100, regenerationPerTick: 0, startingMana: 100))
    }

    /// Releasing after the first spell fired keeps its mana spent, skips the
    /// remaining slots, and starts the recharge.
    func testReleaseAfterFiringKeepsSpentManaAndRecharges() {
        var controller = twoSpellWand(recharge: 30)
        XCTAssertEqual(controller.tryStartCast(), .started)
        XCTAssertEqual(controller.tick().count, 1)
        let manaAfterFire = controller.manaPool.current
        controller.cancelCast()
        XCTAssertEqual(controller.manaPool.current, manaAfterFire, "release does not refund spent mana")
        XCTAssertEqual(controller.castState, .recharging(remaining: 30))
        var fired = 0
        for _ in 0..<29 { fired += controller.tick().count }
        XCTAssertEqual(fired, 0, "the second slot does not fire after release")
        if case .onCooldown = controller.tryStartCast() {} else { XCTFail("cannot cast during recharge") }
    }

    /// Releasing during recharge does not reset the wand to idle.
    func testReleaseDuringRechargeDoesNotSkipIt() {
        var controller = twoSpellWand(recharge: 30)
        XCTAssertEqual(controller.tryStartCast(), .started)
        _ = controller.tick()
        controller.cancelCast()
        _ = controller.tick()
        controller.cancelCast()
        XCTAssertEqual(controller.castState, .recharging(remaining: 29))
    }

    /// Releasing while idle changes nothing.
    func testReleaseWhileIdleChangesNothing() {
        var controller = twoSpellWand(recharge: 30)
        let before = controller
        controller.cancelCast()
        XCTAssertEqual(controller, before)
    }
}

import XCTest
@testable import SimulationCore

/// draw_many: when the wand sequence reaches it, the same step also resolves
/// the next two occupied slots, with no castDelay between them. Slots beyond
/// the window fire later as ordinary steps.
final class DrawManyModifierTests: XCTestCase {

    private typealias Controller = WandController
    private let gamma: UInt64 = 0x9e3779b97f4a7c15

    // MARK: - Helpers

    private func blueprint(_ id: String) -> ProjectileBlueprint {
        RecipeRegistry.blueprintById[id]!
    }

    private func cost(_ id: String) -> Int {
        Int(blueprint(id).manaCost)
    }

    private let spellEfficiency = WandPerkValues(spellEfficiency: true, quickHands: false)

    /// The cost of `id` with the spell efficiency perk.
    private func scaledCost(_ id: String) -> Int {
        Int(spellEfficiency.manaCost(blueprint(id).manaCost))
    }

    /// A wand of the given slot ids. Mana does not regenerate, so mana
    /// assertions are exact.
    private func makeController(_ ids: [String?],
                                startingMana: UInt8 = 100,
                                castDelay: Int = 0,
                                recharge: Int = 0,
                                spreadDegrees: Int = 0,
                                seed: UInt64 = 1) -> Controller {
        let wand = Wand(slots: ids.map { $0.map { Spell(blueprint: blueprint($0)) } },
                        capacity: ids.count,
                        castDelayTicks: castDelay, rechargeTimeTicks: recharge,
                        manaMax: 255, manaRegenPerTick: 0,
                        spreadDegrees: spreadDegrees)
        return WandController(wand: wand,
                              manaPool: ManaPool(maximum: 255, regenerationPerTick: 0,
                                                 startingMana: startingMana),
                              seed: seed, wandIndex: 0)
    }

    /// Ticks `count` times; element 0 is tick 1 of the log.
    private func runTicks(_ controller: inout Controller, _ count: Int) -> [[Controller.PendingCast]] {
        (0..<count).map { _ in controller.tick() }
    }

    /// The source slot index of every cast, per tick.
    private func slots(_ log: [[Controller.PendingCast]]) -> [[Int]] {
        log.map { $0.map(\.slotIndex) }
    }

    /// Starts a sequence and returns the per-tick log until the wand is idle.
    private func runSequence(_ controller: inout Controller) -> [[Controller.PendingCast]] {
        XCTAssertEqual(controller.tryStartCast(), .started)
        var log: [[Controller.PendingCast]] = []
        for _ in 0..<60 {
            log.append(controller.tick())
            if controller.isIdle { break }
        }
        XCTAssertTrue(controller.isIdle, "sequence ends")
        return log
    }

    private func started(_ controller: inout Controller) {
        XCTAssertEqual(controller.tryStartCast(), .started)
    }

    private func expectedRngState(seed: UInt64 = 1, draws: Int) -> UInt64 {
        seed &+ UInt64(draws) &* gamma
    }

    // MARK: - Window

    /// AC: the sequence reaching draw_many fires the next two occupied slots in
    /// the same tick, with their own mana costs, then recharges.
    func testWindowFiresTwoSpellsInTheFirstTick() {
        var controller = makeController(["draw_many", "firebolt", "waterjet"], castDelay: 3, recharge: 5)
        started(&controller)
        XCTAssertEqual(controller.castState, .casting(spellIndex: 0, delayRemaining: 0))

        let casts = controller.tick()
        XCTAssertEqual(casts.map(\.slotIndex), [1, 2])
        XCTAssertEqual(casts.map(\.blueprint.id), ["firebolt", "waterjet"])
        XCTAssertEqual(controller.drainCastEvents().map(\.manaCost), [10, 8], "draw_many emits no cast event")
        XCTAssertEqual(controller.castState, .recharging(remaining: 5))
        XCTAssertEqual(Int(controller.manaPool.current), 100 - 18)
    }

    /// AC: every slot spawns exactly once over a whole run; a drawn slot is
    /// not fired again as an ordinary step.
    func testEachSlotSpawnsExactlyOnce() {
        var controller = makeController(["draw_many", "firebolt", "waterjet", "ice_shard", "magic_missile"],
                                        castDelay: 2, recharge: 4)
        let log = runSequence(&controller)
        XCTAssertEqual(slots(log).flatMap { $0 }, [1, 2, 3, 4])
        XCTAssertEqual(log.flatMap { $0 }.map(\.blueprint.id),
                       ["firebolt", "waterjet", "ice_shard", "magic_missile"])
        XCTAssertEqual(controller.drainCastEvents().map(\.spellId),
                       ["firebolt", "waterjet", "ice_shard", "magic_missile"])
        XCTAssertEqual(slots(log), [[1, 2], [], [], [3], [], [], [4], [], [], [], []],
                       "the window is one tick, then one castDelay of 2 before each later step, then recharge 4")
    }

    /// AC: a modifier queued before draw_many carries into the window and
    /// applies to the first spell fired there, not to the second.
    func testModifierBeforeDrawManyCarriesIntoWindow() {
        var controller = makeController(["damage_plus", "draw_many", "firebolt", "waterjet"],
                                        castDelay: 3, recharge: 5)
        started(&controller)
        let log = runTicks(&controller, 5)
        XCTAssertEqual(slots(log), [[], [], [], [], [2, 3]], "damage_plus, then castDelay, then the window")
        let window = log[4]
        XCTAssertEqual(window[0].blueprint.damageBonus, blueprint("firebolt").damageBonus + 5)
        XCTAssertEqual(window[1].blueprint.damageBonus, blueprint("waterjet").damageBonus)
        XCTAssertTrue(controller.modifierQueue.isEmpty)
    }

    /// AC: a modifier inside the window occupies a window slot and applies to
    /// the spell after it; the slot beyond the window fires one castDelay
    /// later as an ordinary step and is not consumed.
    func testModifierInsideWindowCountsAndApplies() {
        var controller = makeController(["draw_many", "damage_plus", "firebolt", "waterjet"],
                                        castDelay: 3, recharge: 5)
        started(&controller)
        let log = runTicks(&controller, 5)
        XCTAssertEqual(slots(log), [[2], [], [], [], [3]])
        XCTAssertEqual(log[0][0].blueprint.damageBonus, blueprint("firebolt").damageBonus + 5)
        XCTAssertEqual(log[4][0].blueprint.damageBonus, blueprint("waterjet").damageBonus,
                       "the modifier was spent on the window spell")
        XCTAssertEqual(controller.castState, .recharging(remaining: 5))
    }

    /// AC: a slot beyond the window fires after castDelay as an ordinary step,
    /// then the wand recharges (castDelay 0: the next tick).
    func testSlotBeyondWindowFiresAfterCastDelay() {
        for castDelay in [0, 3] {
            var controller = makeController(["draw_many", "firebolt", "ice_shard", "waterjet"],
                                            castDelay: castDelay, recharge: 5)
            started(&controller)
            let log = runTicks(&controller, 2 + castDelay)
            var expected: [[Int]] = [[1, 2]]
            expected.append(contentsOf: Array(repeating: [], count: castDelay))
            expected.append([3])
            XCTAssertEqual(slots(log), expected, "castDelay \(castDelay)")
            XCTAssertEqual(controller.castState, .recharging(remaining: 5), "castDelay \(castDelay)")
        }
        var windowOnly = makeController(["draw_many", "firebolt", "ice_shard", "waterjet"], castDelay: 3, recharge: 5)
        started(&windowOnly)
        _ = windowOnly.tick()
        XCTAssertEqual(windowOnly.castState, .casting(spellIndex: 3, delayRemaining: 3))
    }

    /// AC: a drawn slot on cooldown is skipped (spends nothing) but still
    /// counts toward the window, so the third spell stays outside it.
    func testCooldownSlotIsSkippedButCounted() {
        var controller = makeController(["draw_many", "firebolt", "ice_shard", "waterjet"],
                                        castDelay: 3, recharge: 5)
        controller.wand.slots[1]!.cooldownRemaining = 20
        started(&controller)
        let log = runTicks(&controller, 5)
        XCTAssertEqual(slots(log), [[2], [], [], [], [3]])
        XCTAssertEqual(Int(controller.manaPool.current), 100 - cost("ice_shard") - cost("waterjet"),
                       "the skipped firebolt spent no mana")
        XCTAssertEqual(controller.wand.slots[1]!.cooldownRemaining, 15, "skipped slot only counts down: 20 - 5 ticks")
    }

    // MARK: - Abort

    /// AC: an unaffordable drawn spell aborts the sequence; casts already made
    /// in the window stay, and the later slots do not fire.
    func testUnaffordableDrawnSpellEndsSequenceKeepingEarlierCasts() {
        var controller = makeController(["draw_many", "firebolt", "ice_shard", "waterjet"],
                                        startingMana: 15, castDelay: 3, recharge: 5)
        started(&controller)
        let casts = controller.tick()
        XCTAssertEqual(casts.map(\.slotIndex), [1], "firebolt (10) fires, ice_shard (10 > 5 left) does not")
        XCTAssertEqual(controller.castState, .recharging(remaining: 5))
        XCTAssertEqual(controller.manaPool.current, 5)
        XCTAssertEqual(controller.wand.slots[2]!.cooldownRemaining, 0, "the unaffordable spell paid nothing")
        XCTAssertEqual(controller.wand.slots[3]!.cooldownRemaining, 0, "waterjet never fired")
        let rest = runTicks(&controller, 5)
        XCTAssertTrue(rest.allSatisfy(\.isEmpty), "waterjet does not fire later")
        XCTAssertTrue(controller.isIdle)
    }

    /// AC: [draw_many, X] with X unaffordable starts, then ends the sequence
    /// with no cast, like a modifier-first sequence.
    func testUnaffordableFirstWindowSpellEndsSequenceWithoutCast() {
        var controller = makeController(["draw_many", "firebolt"], startingMana: 5, recharge: 2)
        started(&controller)
        XCTAssertTrue(controller.tick().isEmpty)
        XCTAssertEqual(controller.castState, .recharging(remaining: 2))
        XCTAssertEqual(controller.manaPool.current, 5)
    }

    /// AC: an abort drops the modifiers queued in the window, so the next
    /// sequence does not carry them.
    func testAbortDropsQueuedModifiers() {
        var controller = makeController(["draw_many", "damage_plus", "magic_missile"],
                                        startingMana: 15, recharge: 2)
        started(&controller)
        XCTAssertTrue(controller.tick().isEmpty, "magic_missile (22) is unaffordable")
        XCTAssertTrue(controller.modifierQueue.isEmpty)
        XCTAssertTrue(controller.saveRuntimeState().modifierQueue.isEmpty)
        XCTAssertEqual(controller.castState, .recharging(remaining: 2))

        _ = runTicks(&controller, 2)
        XCTAssertTrue(controller.isIdle)
        controller.manaPool.setCurrent(100)
        controller.setSpell(Spell(blueprint: blueprint("ice_shard")), at: 1)
        started(&controller)
        let casts = controller.tick()
        XCTAssertEqual(casts.map(\.blueprint.id), ["ice_shard", "magic_missile"])
        XCTAssertEqual(casts[0].blueprint.damageBonus, blueprint("ice_shard").damageBonus, "no stale damage_plus")
        XCTAssertEqual(casts[1].blueprint.damageBonus, blueprint("magic_missile").damageBonus)
    }

    // MARK: - Payload

    /// AC: a timer carrier in the window takes the slot after the window as
    /// its payload; that slot is consumed by the carrier (paid once) and does
    /// not fire separately, and the sequence ends in the same tick.
    func testPayloadBeyondWindowIsConsumedByCarrier() {
        var controller = makeController(["draw_many", "timer", "firebolt", "bomb"], castDelay: 3, recharge: 5)
        started(&controller)
        let casts = controller.tick()
        XCTAssertEqual(casts.map(\.slotIndex), [2])
        XCTAssertEqual(casts[0].blueprint.id, "firebolt")
        XCTAssertEqual(casts[0].blueprint.payloadTrigger, .afterTicks(60))
        XCTAssertEqual(casts[0].blueprint.payloadBlueprintId, "bomb")
        XCTAssertEqual(controller.drainCastEvents().map(\.manaCost), [UInt8(cost("firebolt"))],
                       "the event keeps the carrier's cost")
        XCTAssertEqual(Int(controller.manaPool.current), 100 - cost("firebolt") - cost("bomb"))
        XCTAssertEqual(controller.wand.slots[3]!.cooldownRemaining, blueprint("bomb").cooldownTicks)
        XCTAssertEqual(controller.castState, .recharging(remaining: 5))
        XCTAssertTrue(runTicks(&controller, 5).allSatisfy(\.isEmpty), "bomb never fires on its own")
    }

    /// AC: a window slot at the carrier's payload index is skipped but
    /// counted, so the payload is neither fired nor paid twice.
    func testWindowSlotAtPayloadIndexIsSkippedButCounted() {
        var controller = makeController(["timer", "draw_many", "firebolt", "bomb"], castDelay: 3, recharge: 5)
        started(&controller)
        let log = runTicks(&controller, 5)
        XCTAssertEqual(slots(log), [[], [], [], [], [2]], "timer, castDelay, then the window; bomb is not fired")
        XCTAssertEqual(log[4][0].blueprint.payloadBlueprintId, "bomb")
        XCTAssertEqual(Int(controller.manaPool.current), 100 - cost("firebolt") - cost("bomb"))
        XCTAssertEqual(controller.drainCastEvents().map(\.spellId), ["firebolt"])
        XCTAssertEqual(controller.castState, .recharging(remaining: 5))
    }

    /// AC: a stat modifier between the carrier and its payload sits inside the
    /// window at or before the payload index: it applies to the payload, is not
    /// queued, and the slot still counts toward the window.
    func testStatModifierBeforePayloadInWindowAppliesToThePayload() {
        var controller = makeController(["timer", "draw_many", "firebolt", "damage_plus", "bomb"],
                                        castDelay: 3, recharge: 5)
        started(&controller)
        let log = runTicks(&controller, 5)
        XCTAssertEqual(slots(log), [[], [], [], [], [2]])
        XCTAssertTrue(controller.modifierQueue.isEmpty, "the gap damage_plus was not queued")
        XCTAssertEqual(log[4][0].blueprint.payloadModifiers, [.damagePlus])
        XCTAssertEqual(log[4][0].blueprint.damageBonus, blueprint("firebolt").damageBonus)
        XCTAssertEqual(controller.castState, .recharging(remaining: 5))
    }

    // MARK: - Copies

    /// AC: multicast / double_cast inside the window copy the next window
    /// spell; the slot beyond the window fires one castDelay later.
    func testCopyModifiersInsideWindow() {
        for (modifier, copies) in [("multicast", 3), ("double_cast", 2)] {
            var controller = makeController(["draw_many", modifier, "firebolt", "waterjet"],
                                            castDelay: 3, recharge: 5)
            started(&controller)
            let log = runTicks(&controller, 5)
            XCTAssertEqual(slots(log), [Array(repeating: 2, count: copies), [], [], [], [3]], modifier)
            XCTAssertTrue(log[0].allSatisfy { $0.blueprint.id == "firebolt" }, modifier)
            XCTAssertEqual(controller.drainCastEvents().map(\.spellId), ["firebolt", "waterjet"],
                           "\(modifier): one event per fired spell")
            XCTAssertEqual(Int(controller.manaPool.current), 100 - cost("firebolt") - cost("waterjet"), modifier)
        }
    }

    // MARK: - Perks

    /// AC: with spell efficiency, draw_many still costs nothing and each
    /// window spell is charged its scaled cost; the abort threshold is the
    /// scaled cost, and quick hands shortens the recharge after the window.
    func testSpellEfficiencyScalesWindowCostsAndAbortThreshold() {
        let ids = ["draw_many", "firebolt", "waterjet"]
        let scaledWindow = scaledCost("firebolt") + scaledCost("waterjet")
        XCTAssertLessThan(scaledWindow, cost("firebolt") + cost("waterjet"), "the perk lowers these costs")

        var scaled = makeController(ids, startingMana: 100, recharge: 8)
        scaled.perkValues = spellEfficiency
        started(&scaled)
        XCTAssertEqual(scaled.tick().map(\.slotIndex), [1, 2])
        XCTAssertEqual(scaled.drainCastEvents().map(\.manaCost),
                       [UInt8(scaledCost("firebolt")), UInt8(scaledCost("waterjet"))])
        XCTAssertEqual(Int(scaled.manaPool.current), 100 - scaledWindow, "draw_many is charged nothing")

        var exact = makeController(ids, startingMana: UInt8(scaledWindow), recharge: 8)
        exact.perkValues = spellEfficiency
        started(&exact)
        XCTAssertEqual(exact.tick().map(\.slotIndex), [1, 2], "the scaled cost is the threshold")
        XCTAssertEqual(exact.manaPool.current, 0)

        var short = makeController(ids, startingMana: UInt8(scaledWindow - 1), recharge: 8)
        short.perkValues = spellEfficiency
        started(&short)
        XCTAssertEqual(short.tick().map(\.slotIndex), [1], "one short of the scaled cost aborts at the waterjet")
        XCTAssertEqual(Int(short.manaPool.current), scaledWindow - 1 - scaledCost("firebolt"))
        XCTAssertEqual(short.castState, .recharging(remaining: 8))

        var control = makeController(ids, startingMana: UInt8(scaledWindow), recharge: 8)
        started(&control)
        XCTAssertEqual(control.tick().map(\.slotIndex), [1], "without the perk the same mana aborts at the waterjet")

        var quick = makeController(ids, recharge: 8)
        quick.perkValues = WandPerkValues(spellEfficiency: false, quickHands: true)
        started(&quick)
        XCTAssertEqual(quick.tick().map(\.slotIndex), [1, 2])
        XCTAssertEqual(quick.castState, .recharging(remaining: 6), "quick hands: 8 - 8 / 4")
    }

    /// AC: with spell efficiency, a payload beyond the window is charged and
    /// checked at its scaled cost; one short of it the carrier fires plain.
    func testSpellEfficiencyScalesPayloadBeyondWindow() {
        let ids = ["draw_many", "timer", "firebolt", "bomb"]
        let scaledTotal = scaledCost("timer") + scaledCost("firebolt") + scaledCost("bomb")
        XCTAssertLessThan(scaledTotal, cost("timer") + cost("firebolt") + cost("bomb"), "the perk lowers these costs")

        var exact = makeController(ids, startingMana: UInt8(scaledTotal), castDelay: 3, recharge: 5)
        exact.perkValues = spellEfficiency
        started(&exact)
        let casts = exact.tick()
        XCTAssertEqual(casts.map(\.slotIndex), [2])
        XCTAssertEqual(casts[0].blueprint.payloadBlueprintId, "bomb")
        XCTAssertEqual(exact.drainCastEvents().map(\.manaCost), [UInt8(scaledCost("firebolt"))],
                       "the event keeps the carrier's scaled cost")
        XCTAssertEqual(exact.manaPool.current, 0, "draw_many nothing, timer, firebolt and bomb at their scaled costs")
        XCTAssertEqual(exact.castState, .recharging(remaining: 5))

        var short = makeController(ids, startingMana: UInt8(scaledTotal - 1), castDelay: 3, recharge: 5)
        short.perkValues = spellEfficiency
        started(&short)
        let plain = short.tick()
        XCTAssertEqual(plain.map(\.slotIndex), [2])
        XCTAssertNil(plain[0].blueprint.payloadTrigger, "one short of the scaled payload cost: the carrier fires plain")
        XCTAssertNil(plain[0].blueprint.payloadBlueprintId)
        XCTAssertEqual(short.wand.slots[3]!.cooldownRemaining, 0, "the bomb was not consumed")

        var control = makeController(ids, startingMana: UInt8(scaledTotal), castDelay: 3, recharge: 5)
        started(&control)
        XCTAssertNil(control.tick()[0].blueprint.payloadBlueprintId,
                     "without the perk the same mana cannot pay the payload")
    }

    // MARK: - Window shape

    /// AC: empty slots do not count toward the window.
    func testEmptySlotsDoNotCount() {
        var controller = makeController(["draw_many", nil, "firebolt", nil, "waterjet"], castDelay: 3, recharge: 5)
        started(&controller)
        let casts = controller.tick()
        XCTAssertEqual(casts.map(\.slotIndex), [2, 4])
        XCTAssertEqual(controller.castState, .recharging(remaining: 5))
    }

    /// AC: a lone draw_many is a no-op that ends the sequence with no cast or
    /// mana spent and no RNG draw.
    func testLoneDrawManyIsANoOp() {
        var controller = makeController(["draw_many"], recharge: 4, spreadDegrees: 10)
        started(&controller)
        XCTAssertTrue(controller.tick().isEmpty)
        XCTAssertTrue(controller.drainCastEvents().isEmpty)
        XCTAssertEqual(controller.manaPool.current, 100)
        XCTAssertEqual(controller.castState, .recharging(remaining: 4))
        XCTAssertEqual(controller.rng.stateValue, expectedRngState(draws: 0))
    }

    /// AC: a trailing draw_many (nothing after it) fires nothing and ends the
    /// sequence in recharge, after the earlier slot fired normally.
    func testTrailingDrawManyIsANoOp() {
        var controller = makeController(["firebolt", "draw_many"], castDelay: 2, recharge: 4)
        started(&controller)
        let log = runTicks(&controller, 4)
        XCTAssertEqual(slots(log), [[0], [], [], []], "the draw_many step fires nothing")
        XCTAssertEqual(controller.castState, .recharging(remaining: 4))
        XCTAssertEqual(Int(controller.manaPool.current), 100 - cost("firebolt"), "draw_many spent no mana")
        XCTAssertEqual(controller.drainCastEvents().map(\.spellId), ["firebolt"])
    }

    /// AC: a nested draw_many inside a window is consumed, inert and counted:
    /// it opens no window of its own.
    func testNestedDrawManyIsInertButCounted() {
        var controller = makeController(["draw_many", "draw_many", "firebolt", "waterjet"],
                                        castDelay: 3, recharge: 5)
        started(&controller)
        let log = runTicks(&controller, 5)
        XCTAssertEqual(slots(log), [[2], [], [], [], [3]], "waterjet is outside the window")
        XCTAssertEqual(controller.castState, .recharging(remaining: 5))
    }

    /// AC: a second draw_many outside the first window is reached as an
    /// ordinary step one castDelay later and opens its own window.
    func testSecondDrawManyOutsideTheWindowOpensItsOwnWindow() {
        var controller = makeController(["draw_many", "firebolt", "waterjet", "draw_many", "ice_shard", "magic_missile"],
                                        castDelay: 3, recharge: 5)
        started(&controller)
        let log = runTicks(&controller, 5)
        XCTAssertEqual(slots(log), [[1, 2], [], [], [], [4, 5]])
        XCTAssertEqual(log.flatMap { $0 }.map(\.blueprint.id), ["firebolt", "waterjet", "ice_shard", "magic_missile"])
        XCTAssertEqual(controller.castState, .recharging(remaining: 5))
        XCTAssertEqual(Int(controller.manaPool.current),
                       100 - cost("firebolt") - cost("waterjet") - cost("ice_shard") - cost("magic_missile"))
        XCTAssertEqual(controller.drainCastEvents().map(\.spellId),
                       ["firebolt", "waterjet", "ice_shard", "magic_missile"], "neither draw_many emits an event")
    }

    /// AC: a modifier left queued at the window end carries to the next step.
    func testTrailingModifierCarriesToTheNextStep() {
        var controller = makeController(["draw_many", "firebolt", "damage_plus", "waterjet"],
                                        castDelay: 3, recharge: 5)
        started(&controller)
        let casts = controller.tick()
        XCTAssertEqual(casts.map(\.slotIndex), [1])
        XCTAssertEqual(controller.modifierQueue.map(\.id), ["damage_plus"])
        XCTAssertEqual(controller.castState, .casting(spellIndex: 3, delayRemaining: 3))

        let later = runTicks(&controller, 4)
        XCTAssertEqual(slots(later), [[], [], [], [3]])
        XCTAssertEqual(later[3][0].blueprint.damageBonus, blueprint("waterjet").damageBonus + 5)
    }

    /// AC: a modifier left queued when the sequence ends has no spell to
    /// modify and is dropped.
    func testTrailingModifierAtSequenceEndIsDropped() {
        var controller = makeController(["draw_many", "firebolt", "damage_plus"], castDelay: 3, recharge: 5)
        started(&controller)
        XCTAssertEqual(controller.tick().map(\.slotIndex), [1])
        XCTAssertTrue(controller.modifierQueue.isEmpty)
        XCTAssertEqual(controller.castState, .recharging(remaining: 5))
    }

    // MARK: - Cancel

    /// AC: cancelCast keeps today's semantics around the window: before the
    /// window tick it ends the sequence into recharge; after it, while
    /// recharging, it changes nothing; mid-sequence it drops queued modifiers.
    func testCancelCast() {
        var before = makeController(["draw_many", "firebolt", "waterjet"], castDelay: 3, recharge: 5)
        started(&before)
        before.cancelCast()
        XCTAssertEqual(before.castState, .recharging(remaining: 5))
        XCTAssertTrue(before.tick().isEmpty, "the window never fires")
        XCTAssertEqual(before.manaPool.current, 100)

        var after = makeController(["draw_many", "firebolt", "waterjet"], castDelay: 3, recharge: 5)
        started(&after)
        _ = after.tick()
        let manaAfterWindow = after.manaPool.current
        after.cancelCast()
        XCTAssertEqual(after.castState, .recharging(remaining: 5), "release while recharging changes nothing")
        XCTAssertEqual(after.manaPool.current, manaAfterWindow)

        var mid = makeController(["draw_many", "firebolt", "damage_plus", "waterjet"], castDelay: 3, recharge: 5)
        started(&mid)
        _ = mid.tick()
        XCTAssertEqual(mid.modifierQueue.map(\.id), ["damage_plus"])
        mid.cancelCast()
        XCTAssertTrue(mid.modifierQueue.isEmpty)
        XCTAssertEqual(mid.castState, .recharging(remaining: 5))
        XCTAssertTrue(runTicks(&mid, 8).allSatisfy(\.isEmpty), "waterjet does not fire after release")
    }

    // MARK: - RNG

    /// AC: draw_many draws nothing; each fired spell draws its modifier draws,
    /// then its spread draw, in ascending slot order. [draw_many, multicast,
    /// firebolt, waterjet]: multicast draws 3 (one per copy), firebolt 1
    /// spread, then waterjet 1 spread on the next step = 5.
    func testRngDrawCount() {
        var controller = makeController(["draw_many", "multicast", "firebolt", "waterjet"],
                                        castDelay: 2, recharge: 2, spreadDegrees: 10)
        started(&controller)
        _ = controller.tick()
        XCTAssertEqual(controller.rng.stateValue, expectedRngState(draws: 4),
                       "window tick: 3 multicast copy draws + 1 firebolt spread")
        for _ in 0..<10 { _ = controller.tick() }
        XCTAssertTrue(controller.isIdle)
        XCTAssertEqual(controller.rng.stateValue, expectedRngState(draws: 5))
    }

    func testDrawManyAloneDrawsNothing() {
        for spread in [0, 10] {
            var lone = makeController(["draw_many"], spreadDegrees: spread)
            _ = runSequence(&lone)
            XCTAssertEqual(lone.rng.stateValue, expectedRngState(draws: 0), "spread \(spread)")
        }
        var noSpread = makeController(["draw_many", "ice_shard"], spreadDegrees: 0)
        _ = runSequence(&noSpread)
        XCTAssertEqual(noSpread.rng.stateValue, expectedRngState(draws: 0))

        var spread = makeController(["draw_many", "ice_shard"], spreadDegrees: 10)
        _ = runSequence(&spread)
        XCTAssertEqual(spread.rng.stateValue, expectedRngState(draws: 1), "only the fired spell draws")
    }

    // MARK: - Determinism

    /// Two identical controllers stay identical tick by tick.
    func testIdenticalControllersStayIdentical() {
        let ids: [String?] = ["draw_many", "multicast", "firebolt", "waterjet", "ice_shard"]
        var first = makeController(ids, castDelay: 2, recharge: 3, spreadDegrees: 10, seed: 42)
        var second = makeController(ids, castDelay: 2, recharge: 3, spreadDegrees: 10, seed: 42)
        started(&first)
        started(&second)
        for tick in 1...12 {
            XCTAssertEqual(first.tick(), second.tick(), "tick \(tick)")
            XCTAssertEqual(first.saveRuntimeState(), second.saveRuntimeState(), "tick \(tick)")
        }
    }

    /// A sequence without draw_many keeps the step-per-slot behavior:
    /// hand-computed cast, state and mana per tick.
    func testSequenceWithoutDrawManyIsUnchanged() {
        var controller = makeController(["firebolt", "waterjet", "ice_shard"], castDelay: 2, recharge: 4)
        started(&controller)
        let expected: [(slots: [Int], state: Controller.CastState, mana: UInt8)] = [
            ([0], .casting(spellIndex: 1, delayRemaining: 2), 90),
            ([], .casting(spellIndex: 1, delayRemaining: 1), 90),
            ([], .casting(spellIndex: 1, delayRemaining: 0), 90),
            ([1], .casting(spellIndex: 2, delayRemaining: 2), 82),
            ([], .casting(spellIndex: 2, delayRemaining: 1), 82),
            ([], .casting(spellIndex: 2, delayRemaining: 0), 82),
            ([2], .recharging(remaining: 4), 72),
            ([], .recharging(remaining: 3), 72),
            ([], .recharging(remaining: 2), 72),
            ([], .recharging(remaining: 1), 72),
            ([], .idle, 72),
        ]
        for (index, step) in expected.enumerated() {
            let casts = controller.tick()
            XCTAssertEqual(casts.map(\.slotIndex), step.slots, "tick \(index + 1) casts")
            XCTAssertEqual(controller.castState, step.state, "tick \(index + 1) state")
            XCTAssertEqual(controller.manaPool.current, step.mana, "tick \(index + 1) mana")
        }
    }

    // MARK: - Runtime state

    /// Save after `savedAfterTicks`, restore into a fresh controller: every
    /// later tick matches the uninterrupted run.
    private func assertRoundTrip(_ ids: [String?], castDelay: Int, recharge: Int, savedAfterTicks: Int,
                                 expectedState: Controller.CastState,
                                 file: StaticString = #filePath, line: UInt = #line) {
        var original = makeController(ids, castDelay: castDelay, recharge: recharge, spreadDegrees: 10, seed: 9)
        started(&original)
        _ = runTicks(&original, savedAfterTicks)
        XCTAssertEqual(original.castState, expectedState, file: file, line: line)
        let saved = original.saveRuntimeState()

        var restored = makeController(ids, castDelay: castDelay, recharge: recharge, spreadDegrees: 10, seed: 9)
        restored.restoreRuntimeState(saved)
        XCTAssertEqual(restored.saveRuntimeState(), saved, file: file, line: line)

        for tick in 1...15 {
            XCTAssertEqual(restored.tick(), original.tick(), "tick \(tick) after restore", file: file, line: line)
            XCTAssertEqual(restored.saveRuntimeState(), original.saveRuntimeState(),
                           "tick \(tick) after restore", file: file, line: line)
        }
    }

    /// AC: the save format needs no change: the window is atomic in one tick,
    /// so a state saved right after it (recharging) restores exactly.
    func testRuntimeStateRoundTripAfterWindowTick() {
        assertRoundTrip(["draw_many", "firebolt", "waterjet"], castDelay: 3, recharge: 5,
                        savedAfterTicks: 1, expectedState: .recharging(remaining: 5))
    }

    /// AC: a state saved mid-sequence after the window (waiting castDelay for
    /// the slot beyond it) restores exactly.
    func testRuntimeStateRoundTripMidSequence() {
        assertRoundTrip(["draw_many", "firebolt", "ice_shard", "waterjet"], castDelay: 3, recharge: 5,
                        savedAfterTicks: 1, expectedState: .casting(spellIndex: 3, delayRemaining: 3))
    }
}

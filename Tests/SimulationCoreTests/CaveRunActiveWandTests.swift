/// `CaveRun` owns the active wand's slots and selected slot: checked edits,
/// their refusals, and their survival across sanctuary exit, level change,
/// shop purchase and save round trip.
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class CaveRunActiveWandTests: XCTestCase {

    // MARK: - Helpers

    private func makeRun(modifiers: RunModifiers = .none) throws -> CaveRun {
        try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, modifiers: modifiers)
    }

    private func makeSanctuaryRun() throws -> CaveRun {
        var run = try makeRun()
        run.levelComplete = true
        let sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: RecipeRegistry.standard.recipes.map(\.id)))
        XCTAssertNotEqual(sanctuary.sanctuaryState, .notInSanctuary)
        return sanctuary
    }

    /// Spells for `ids` (nil for an empty slot), padded with nil to `slotCount`.
    private func buffer(_ ids: [String?], slotCount: Int) throws -> [Spell?] {
        var slots: [Spell?] = try ids.map { id -> Spell? in
            guard let id else { return nil }
            return Spell(blueprint: try XCTUnwrap(RecipeRegistry.blueprintById[id], id))
        }
        while slots.count < slotCount { slots.append(nil) }
        return slots
    }

    // MARK: - Survival across run transitions

    func testCommittedSlotsSurviveSanctuaryExit() throws {
        var sanctuary = try makeSanctuaryRun()
        let edit = try buffer(["ice_shard", nil, "firebolt"], slotCount: sanctuary.wands[0].slots.count)
        XCTAssertEqual(sanctuary.commitActiveWandSlots(edit), .applied)
        XCTAssertEqual(sanctuary.selectActiveWandSlot(2), .applied)

        let next = try XCTUnwrap(sanctuary.exitSanctuary())
        XCTAssertEqual(next.wands[0].slots, edit)
        XCTAssertEqual(next.wands[0].activeSlotIndex, 2)
    }

    func testCommittedSlotsSurviveNextLevelWithoutSanctuary() throws {
        var run = try makeRun(modifiers: .noSanctuary)
        let edit = try buffer(["waterjet", "firebolt"], slotCount: run.wands[0].slots.count)
        XCTAssertEqual(run.commitActiveWandSlots(edit), .applied)

        run.levelComplete = true
        let next = try XCTUnwrap(run.nextLevel(unlockedSpellIds: RecipeRegistry.standard.recipes.map(\.id)))
        XCTAssertEqual(next.wands[0].slots, edit)
        XCTAssertEqual(next.sanctuaryState, .notInSanctuary)
    }

    func testSelectedSlotSurvivesSaveRoundTrip() throws {
        var run = try makeRun()
        XCTAssertEqual(run.selectActiveWandSlot(2), .applied)

        let runtimes = run.wands.map { WandController(wand: $0, manaPool: ManaPool()).saveRuntimeState() }
        let state = try XCTUnwrap(run.makeSaveState(wandRuntime: runtimes))
        let codec = SaveCodec()
        let decoded = try codec.decodeRun(try codec.encodeRun(state))
        let restored = try CaveRun.restore(from: decoded)

        XCTAssertEqual(restored.wands[0].activeSlotIndex, 2)
        XCTAssertEqual(restored.wands[0].slots, run.wands[0].slots)
    }

    // MARK: - Cycling

    func testCycleWrapsInBothDirections() throws {
        var run = try makeRun()
        let capacity = run.wands[0].capacity
        XCTAssertEqual(run.wands[0].activeSlotIndex, 0)

        XCTAssertEqual(run.cycleActiveWandSlot(by: -1), .applied)
        XCTAssertEqual(run.wands[0].activeSlotIndex, capacity - 1)
        XCTAssertEqual(run.cycleActiveWandSlot(by: 1), .applied)
        XCTAssertEqual(run.wands[0].activeSlotIndex, 0)
        let beforeNoOp = run.wands
        XCTAssertEqual(run.cycleActiveWandSlot(by: 0), .applied)
        XCTAssertEqual(run.wands, beforeNoOp)

        run.wands[0] = Wand(slots: [nil], capacity: 1)
        XCTAssertEqual(run.cycleActiveWandSlot(by: Int.min), .applied)
        XCTAssertEqual(run.wands[0].activeSlotIndex, 0)
        XCTAssertEqual(run.cycleActiveWandSlot(by: Int.max), .applied)
        XCTAssertEqual(run.wands[0].activeSlotIndex, 0)

        // Int.min % 3 == -2 and Int.max % 3 == 1.
        let cases: [(start: Int, delta: Int, expected: Int)] = [
            (0, Int.min, 1),
            (0, Int.max, 1),
            (2, Int.min, 0),
            (2, Int.max, 0),
        ]
        for (start, delta, expected) in cases {
            run.wands[0] = Wand(slots: [nil, nil, nil], activeSlotIndex: start, capacity: 3)
            XCTAssertEqual(run.cycleActiveWandSlot(by: delta), .applied, "start \(start) delta \(delta)")
            XCTAssertEqual(run.wands[0].activeSlotIndex, expected, "start \(start) delta \(delta)")
        }
    }

    // MARK: - Refusals

    func testRefusesBufferWithWrongSlotCount() throws {
        var run = try makeRun()
        let count = run.wands[0].slots.count
        let before = run.wands

        let short = [Spell?](repeating: nil, count: count - 1)
        XCTAssertEqual(run.commitActiveWandSlots(short),
                       .slotCountMismatch(expected: count, actual: count - 1))
        XCTAssertEqual(run.wands, before)

        let long = [Spell?](repeating: nil, count: count + 1)
        XCTAssertEqual(run.commitActiveWandSlots(long),
                       .slotCountMismatch(expected: count, actual: count + 1))
        XCTAssertEqual(run.wands, before)
    }

    func testRefusesOutOfRangeSlotIndex() throws {
        var run = try makeRun()
        let capacity = run.wands[0].capacity
        let before = run.wands

        XCTAssertEqual(run.selectActiveWandSlot(-1), .slotIndexOutOfRange(index: -1, capacity: capacity))
        XCTAssertEqual(run.wands, before)
        XCTAssertEqual(run.selectActiveWandSlot(capacity),
                       .slotIndexOutOfRange(index: capacity, capacity: capacity))
        XCTAssertEqual(run.wands, before)

        let spell = Spell(blueprint: try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"]))
        XCTAssertEqual(run.placeSpellInActiveWand(spell, at: -1),
                       .slotIndexOutOfRange(index: -1, capacity: capacity))
        XCTAssertEqual(run.wands, before)
        XCTAssertEqual(run.placeSpellInActiveWand(spell, at: capacity),
                       .slotIndexOutOfRange(index: capacity, capacity: capacity))
        XCTAssertEqual(run.wands, before)
    }

    func testRefusesEditsWithoutActiveWand() throws {
        var run = try makeRun()
        run.wands = []

        XCTAssertEqual(run.commitActiveWandSlots([nil]), .noActiveWand)
        XCTAssertEqual(run.selectActiveWandSlot(0), .noActiveWand)
        XCTAssertEqual(run.cycleActiveWandSlot(by: 1), .noActiveWand)
        let spell = Spell(blueprint: try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"]))
        XCTAssertEqual(run.placeSpellInActiveWand(spell, at: 0), .noActiveWand)
        XCTAssertTrue(run.wands.isEmpty)
    }

    // MARK: - Placing a gained spell

    func testPlacedSpellStartsReadyAndKeepsOtherSlots() throws {
        var run = try makeRun()
        let edit = try buffer(["firebolt", nil, "ice_shard"], slotCount: run.wands[0].slots.count)
        XCTAssertEqual(run.commitActiveWandSlots(edit), .applied)
        XCTAssertEqual(run.selectActiveWandSlot(2), .applied)
        let before = run.wands

        var spell = Spell(blueprint: try XCTUnwrap(RecipeRegistry.blueprintById["golden_touch"]))
        spell.cooldownRemaining = 30
        spell.modifierApplied = true
        XCTAssertEqual(run.placeSpellInActiveWand(spell, at: 1), .applied)

        let placed = try XCTUnwrap(run.wands[0].slots[1])
        XCTAssertEqual(placed.blueprint.id, "golden_touch")
        XCTAssertEqual(placed.cooldownRemaining, 0)
        XCTAssertFalse(placed.modifierApplied)
        for index in run.wands[0].slots.indices where index != 1 {
            XCTAssertEqual(run.wands[0].slots[index], before[0].slots[index], "slot \(index)")
        }
        XCTAssertEqual(run.wands[0].activeSlotIndex, 2)
        XCTAssertEqual(run.wands[1], before[1])
    }

    func testNewSpellSlotIsFirstEmptyElseSelected() throws {
        let spell = Spell(blueprint: try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"]))
        XCTAssertEqual(Wand(slots: [spell, nil, spell, nil], activeSlotIndex: 2, capacity: 4).slotIndexForNewSpell, 1)
        XCTAssertEqual(Wand(slots: [spell, spell, spell], activeSlotIndex: 2, capacity: 3).slotIndexForNewSpell, 2)
    }

    // MARK: - Commit scope

    func testCommitKeepsSelectedSlotAndWandStats() throws {
        var run = try makeRun()
        XCTAssertEqual(run.selectActiveWandSlot(1), .applied)
        let before = run.wands
        let edit = try buffer(["firebolt", "ice_shard"], slotCount: before[0].slots.count)

        XCTAssertEqual(run.commitActiveWandSlots(edit), .applied)
        XCTAssertEqual(run.wands[0].slots, edit)
        XCTAssertEqual(run.wands[0].activeSlotIndex, 1)
        XCTAssertEqual(run.wands[0].capacity, before[0].capacity)
        XCTAssertEqual(run.wands[0].manaRegenPerTick, before[0].manaRegenPerTick)
        XCTAssertEqual(run.wands[0].manaMax, before[0].manaMax)
        XCTAssertEqual(run.wands[0].castDelayTicks, before[0].castDelayTicks)
        XCTAssertEqual(run.wands[0].rechargeTimeTicks, before[0].rechargeTimeTicks)
        XCTAssertEqual(run.wands[0].spreadDegrees, before[0].spreadDegrees)
        XCTAssertEqual(run.wands[1], before[1])
    }

    func testPurchaseKeepsCommittedEdit() throws {
        var sanctuary = try makeSanctuaryRun()
        let edit = try buffer(["ice_shard", nil, "firebolt"], slotCount: sanctuary.wands[0].slots.count)
        XCTAssertEqual(sanctuary.commitActiveWandSlots(edit), .applied)

        guard case .inSanctuary(let visit) = sanctuary.sanctuaryState else {
            return XCTFail("expected a sanctuary run")
        }
        let offer = try XCTUnwrap(visit.shopInventory.offers.first { $0.kind == .spell })
        guard case .spell(let bought) = offer.item else { return XCTFail(offer.id) }
        sanctuary.testSetRunGold(10_000)
        XCTAssertEqual(sanctuary.purchaseSanctuaryOffer(offer.id), .success(offer: offer))

        XCTAssertEqual(sanctuary.wands[0].slots[0]?.blueprint.id, "ice_shard")
        XCTAssertEqual(sanctuary.wands[0].slots[1]?.blueprint.id, bought.blueprint.id)
        XCTAssertEqual(sanctuary.wands[0].slots[2]?.blueprint.id, "firebolt")
    }
}

import XCTest
@testable import SimulationCore

final class WandAssemblyTests: XCTestCase {
    private let core = WandPart(partType: .core, tier: 2, partId: "core")
    private let grip = WandPart(partType: .grip, tier: 1, partId: "grip")
    private let emitter = WandPart(partType: .emitter, tier: 1, partId: "emitter")
    private let spareCore = WandPart(partType: .core, tier: 0, partId: "spare-core")
    private let spareGrip = WandPart(partType: .grip, tier: 2, partId: "spare-grip")
    private var carried: [WandPart] { [spareCore, core, grip, spareGrip, emitter] }

    private func sanctuary(seed: UInt64 = 1, perks: [PerkType] = []) throws -> CaveRun {
        var run = try CaveRun(seed: seed, width: 128, height: 64)
        for perk in perks {
            XCTAssertTrue(run.selectPerk(perk))
        }
        XCTAssertTrue(run.requestLevelComplete())
        var next = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        next.testSetCarriedParts(carried)
        return next
    }

    private func spell(_ id: String) -> Spell {
        let footprint = SpellFootprint(id: id, cells: [
            SpellFootprintCell(offset: CellPosition(x: 0, y: 0), material: .fire, isPrimary: true)
        ])
        return Spell(blueprint: ProjectileBlueprint(id: id, name: id, primaryMaterial: .fire,
                                                    footprint: footprint))
    }

    private func wand(_ ids: [String?], selected: Int = 0) -> Wand {
        Wand(slots: ids.map { $0.map(spell) }, activeSlotIndex: selected, capacity: ids.count)
    }

    private func composed(_ run: CaveRun) -> Wand {
        WandComposer.composeWand(parts: [core, grip, emitter], baseSeed: run.seed)
    }

    private func assemble(_ run: inout CaveRun) -> WandAssemblyResult {
        run.assembleWand(coreId: "core", gripId: "grip", emitterId: "emitter")
    }

    private func spellIds(_ wand: Wand) -> [String?] {
        wand.slots.map { $0?.blueprint.id }
    }

    private func assertRefusal(_ refusal: WandAssemblyRefusal, in run: inout CaveRun,
                               coreId: String = "core", gripId: String = "grip",
                               emitterId: String = "emitter",
                               file: StaticString = #filePath, line: UInt = #line) {
        let wands = run.wands
        let parts = run.carriedParts
        XCTAssertEqual(run.assembleWand(coreId: coreId, gripId: gripId, emitterId: emitterId),
                       .refused(refusal), file: file, line: line)
        XCTAssertEqual(run.wands, wands, file: file, line: line)
        XCTAssertEqual(run.carriedParts, parts, file: file, line: line)
    }

    func testAssemblyReplacesActiveWandWithComposedStats() throws {
        var run = try sanctuary()
        run.wands[0] = wand([nil, nil, nil, nil])
        let secondary = run.wands[1]

        XCTAssertEqual(assemble(&run), .assembled)

        XCTAssertEqual(run.wands[0], composed(run))
        XCTAssertEqual(run.carriedParts, [spareCore, spareGrip])
        XCTAssertEqual(run.wands[1], secondary)
    }

    func testAssemblyRemovesOnlyTheFirstPartWithAConsumedId() throws {
        var run = try sanctuary()
        let duplicate = WandPart(partType: .core, tier: 0, partId: core.partId)
        run.testSetCarriedParts([core, duplicate, grip, emitter])

        XCTAssertEqual(assemble(&run), .assembled)

        XCTAssertEqual(run.carriedParts, [duplicate])
    }

    func testRefusalNotInSanctuary() throws {
        var run = try CaveRun(seed: 1, width: 128, height: 64)
        run.testSetCarriedParts(carried)
        assertRefusal(.notInSanctuary, in: &run)
    }

    func testRefusalNoActiveWand() throws {
        var run = try sanctuary()
        run.wands = []
        assertRefusal(.noActiveWand, in: &run)
    }

    func testRefusalUnknownPartId() throws {
        var run = try sanctuary()
        assertRefusal(.unknownPart(id: "missing"), in: &run, coreId: "missing")
        assertRefusal(.unknownPart(id: ""), in: &run, gripId: "")
        assertRefusal(.unknownPart(id: "gone"), in: &run, emitterId: "gone")
    }

    func testRefusalWrongPartType() throws {
        var run = try sanctuary()
        assertRefusal(.wrongPartType(id: "grip", expected: .core, actual: .grip), in: &run, coreId: "grip")
        assertRefusal(.wrongPartType(id: "emitter", expected: .grip, actual: .emitter),
                      in: &run, gripId: "emitter")
        assertRefusal(.wrongPartType(id: "core", expected: .emitter, actual: .core),
                      in: &run, emitterId: "core")
    }

    func testRefusalSpellOverflow() throws {
        var run = try sanctuary()
        let capacity = composed(run).capacity
        XCTAssertLessThan(capacity, 8)
        run.wands[0] = wand((0..<8).map { "s\($0)" })
        assertRefusal(.spellOverflow(spells: 8, capacity: capacity), in: &run)
    }

    func testSamePartsAndSeedGiveIdenticalWand() throws {
        var first = try sanctuary(seed: 7)
        var second = try sanctuary(seed: 7)
        XCTAssertEqual(assemble(&first), .assembled)
        XCTAssertEqual(assemble(&second), .assembled)
        XCTAssertEqual(first.wands[0], second.wands[0])
    }

    func testSpellsCompactInOrderAndSelectionFollows() throws {
        var run = try sanctuary()
        var current = wand([nil, "a", nil, "b", "c", nil], selected: 3)
        current.slots[1]?.cooldownRemaining = 9
        current.slots[3]?.modifierApplied = true
        run.wands[0] = current
        XCTAssertGreaterThanOrEqual(composed(run).capacity, 3)

        XCTAssertEqual(assemble(&run), .assembled)

        let result = run.wands[0]
        let padding = [String?](repeating: nil, count: result.capacity - 3)
        XCTAssertEqual(spellIds(result), ["a", "b", "c"] + padding)
        XCTAssertEqual(result.activeSlotIndex, 1)
        XCTAssertEqual(result.activeSpell?.blueprint.id, "b")
        XCTAssertEqual(result.slots.compactMap { $0?.cooldownRemaining }, [0, 0, 0])
        XCTAssertEqual(result.slots.compactMap { $0?.modifierApplied }, [false, false, false])
    }

    func testEmptySelectedSlotSelectsSlotZero() throws {
        var run = try sanctuary()
        run.wands[0] = wand(["a", "b", nil], selected: 2)
        XCTAssertEqual(assemble(&run), .assembled)
        XCTAssertEqual(run.wands[0].activeSlotIndex, 0)
    }

    func testSpellCountEqualToCapacitySucceeds() throws {
        var run = try sanctuary()
        let capacity = composed(run).capacity
        let ids = (0..<capacity).map { "s\($0)" }
        run.wands[0] = wand(ids, selected: capacity - 1)

        XCTAssertEqual(assemble(&run), .assembled)

        XCTAssertEqual(spellIds(run.wands[0]), ids)
        XCTAssertEqual(run.wands[0].activeSlotIndex, capacity - 1)
    }

    func testCapacityPlusOneRefuses() throws {
        var run = try sanctuary()
        let capacity = composed(run).capacity
        run.wands[0] = wand((0...capacity).map { "s\($0)" })
        assertRefusal(.spellOverflow(spells: capacity + 1, capacity: capacity), in: &run)
    }

    func testFasterManaRegenUsesAssembledBaseAfterExit() throws {
        var run = try sanctuary(perks: [.fasterManaRegen])
        let base = composed(run).manaRegenPerTick
        let boosted = FasterManaRegenEffect.boostedRegen(base)
        XCTAssertNotEqual(run.wands[0].manaRegenPerTick, boosted)

        XCTAssertEqual(assemble(&run), .assembled)

        XCTAssertEqual(run.wands[0].manaRegenPerTick, boosted)
        let next = try XCTUnwrap(run.exitSanctuary())
        XCTAssertEqual(next.wands[0].manaRegenPerTick, boosted)
    }

    /// Pins that assembling moves the regen baseline to the composed wand: a
    /// saved and restored run holds one boost over it, and reapplying the perks
    /// never stacks another or reverts to the replaced wand.
    func testRestoredAssembledWandUnderFasterManaRegenStaysSingleBoostAcrossReapplies() throws {
        var run = try sanctuary(perks: [.fasterManaRegen])
        let base = composed(run).manaRegenPerTick
        let boosted = FasterManaRegenEffect.boostedRegen(base)
        let replacedBase = try XCTUnwrap(run.baseWandManaRegen.first)
        XCTAssertNotEqual(boosted, FasterManaRegenEffect.boostedRegen(replacedBase), "the replaced wand's boost would show")
        XCTAssertNotEqual(FasterManaRegenEffect.boostedRegen(boosted), boosted, "a second boost would show")
        XCTAssertEqual(assemble(&run), .assembled)

        let codec = SaveCodec()
        var restored = try CaveRun.restore(from: try codec.decodeRun(try codec.encodeRun(run)))
        XCTAssertEqual(restored.wands[0].manaRegenPerTick, boosted)
        XCTAssertEqual(restored.baseWandManaRegen[0], base)
        for _ in 0..<2 {
            restored.reapplyActivePerks()
            XCTAssertEqual(restored.wands[0].manaRegenPerTick, boosted)
            XCTAssertEqual(restored.baseWandManaRegen[0], base)
        }
    }

    func testSavedRunKeepsAssembledWandAfterExit() throws {
        var run = try sanctuary()
        run.wands[0] = wand([nil, "firebolt", nil], selected: 1)
        XCTAssertEqual(assemble(&run), .assembled)
        let next = try XCTUnwrap(run.exitSanctuary())
        let codec = SaveCodec()

        let restored = try CaveRun.restore(from: try codec.decodeRun(try codec.encodeRun(next)))

        XCTAssertEqual(restored.wands[0].capacity, run.wands[0].capacity)
        XCTAssertEqual(restored.wands[0].activeSlotIndex, run.wands[0].activeSlotIndex)
        XCTAssertEqual(restored.wands[0].castDelayTicks, run.wands[0].castDelayTicks)
        XCTAssertEqual(restored.wands[0].rechargeTimeTicks, run.wands[0].rechargeTimeTicks)
        XCTAssertEqual(restored.wands[0].manaMax, run.wands[0].manaMax)
        XCTAssertEqual(restored.wands[0].manaRegenPerTick, run.wands[0].manaRegenPerTick)
        XCTAssertEqual(restored.wands[0].spreadDegrees, run.wands[0].spreadDegrees)
        XCTAssertEqual(spellIds(restored.wands[0]), spellIds(run.wands[0]))
    }

    func testDefaultSelectionHighestTierEarliestTie() {
        let tied = WandPart(partType: .core, tier: 2, partId: "later-core")
        XCTAssertEqual(WandAssembly.defaultSelection(carried: [spareCore, core, tied, grip, spareGrip]),
                       [.core: "core", .grip: "spare-grip"])
        XCTAssertEqual(WandAssembly.defaultSelection(carried: []), [:])
    }

    func testCycledWrapsInCarriedOrder() {
        let first = WandAssembly.cycled([.core: "spare-core"], type: .core, carried: carried)
        XCTAssertEqual(first[.core], "core")
        let wrapped = WandAssembly.cycled(first, type: .core, carried: carried)
        XCTAssertEqual(wrapped[.core], "spare-core")
        XCTAssertEqual(wrapped[.grip], "spare-grip")
        XCTAssertEqual(wrapped[.emitter], "emitter")
    }

    func testCycledFromStaleSelectionMovesOffTheShownPart() {
        let cycled = WandAssembly.cycled([.core: "consumed"], type: .core, carried: carried)
        XCTAssertEqual(cycled[.core], "spare-core")
    }

    func testCycledFromEmptySelectionMovesOffTheDefault() {
        let cycled = WandAssembly.cycled([:], type: .grip, carried: carried)
        XCTAssertEqual(cycled[.grip], "grip")
        XCTAssertNil(WandAssembly.cycled([:], type: .grip, carried: [core])[.grip])
    }

    func testBoostedRegenClampsAt255() {
        XCTAssertEqual(FasterManaRegenEffect.boostedRegen(0), 0)
        XCTAssertEqual(FasterManaRegenEffect.boostedRegen(3), 5)
        XCTAssertEqual(FasterManaRegenEffect.boostedRegen(169), 254)
        XCTAssertEqual(FasterManaRegenEffect.boostedRegen(170), 255)
        XCTAssertEqual(FasterManaRegenEffect.boostedRegen(171), 255)
        XCTAssertEqual(FasterManaRegenEffect.boostedRegen(255), 255)
    }

    func testHeadlessGrantSkipsCarriedIdsAndCap() throws {
        let grant = CaveRun.headlessWandPartGrant
        var run = try CaveRun(seed: 1, width: 128, height: 64)
        run.testSetCarriedParts([grant[1]])
        run.grantHeadlessWandParts()
        run.grantHeadlessWandParts()
        XCTAssertEqual(run.carriedParts, [grant[1], grant[0]] + grant[2...])

        let filler = (1..<CaveRun.maxCarriedParts).map {
            WandPart(partType: .core, tier: 0, partId: "filler-\($0)")
        }
        run.testSetCarriedParts(filler)
        run.grantHeadlessWandParts()
        XCTAssertEqual(run.carriedParts, filler + [grant[0]])
    }
}

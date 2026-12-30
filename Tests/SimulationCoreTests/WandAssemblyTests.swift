import WorldTestSupport
import XCTest
@testable import SimulationCore

final class WandAssemblyTests: XCTestCase {
    private let core = WandPart(partType: .core, tier: 2, partId: "core")
    private let grip = WandPart(partType: .grip, tier: 1, partId: "grip")
    private let emitter = WandPart(partType: .emitter, tier: 1, partId: "emitter")
    private let spareCore = WandPart(partType: .core, tier: 0, partId: "spare-core")
    private let spareGrip = WandPart(partType: .grip, tier: 2, partId: "spare-grip")
    private var carried: [WandPart] { [spareCore, core, grip, spareGrip, emitter] }

    private func sanctuary(seed: UInt64 = DailyWorld.seed, perks: [PerkType] = []) throws -> CaveRun {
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
        var wand = WandComposer.composeWand(parts: [core, grip, emitter], baseSeed: run.seed)
        wand.installedParts = record(core, grip, emitter)
        return wand
    }

    private func record(_ core: WandPart, _ grip: WandPart, _ emitter: WandPart) -> InstalledWandParts {
        InstalledWandParts(core: core.saveState, grip: grip.saveState, emitter: emitter.saveState)
    }

    /// The `sessionDigest` of a run whose wands have no installed-part record.
    private func unrecordedDigest(_ run: CaveRun) -> UInt64 {
        var digest = fnv1aAppendWord(0, run.simulation.snapshot.digest)
        digest = fnv1aAppendWord(digest, UInt64(run.healthThousandths))
        digest = CreatureTick.appendCreatures(digest, run.creatures)
        if run.playerStatuses.count > 0 {
            digest = CreatureTick.appendStatuses(digest, run.playerStatuses)
        }
        run.simulation.debrisState.appendDigest(to: &digest)
        return digest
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
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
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
        var first = try sanctuary(seed: DailyWorld.seed)
        var second = try sanctuary(seed: DailyWorld.seed)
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

    func testAssemblyRecordsTheThreePartsFieldForField() throws {
        var run = try sanctuary()
        let parts = [
            WandPart(partType: .core, tier: 2,
                     statDeltas: WandStatDeltas(capacityDelta: 2, manaMaxDelta: -3),
                     flags: [.alwaysCast, .chainCast], partId: "core"),
            WandPart(partType: .grip, tier: 1,
                     statDeltas: WandStatDeltas(castDelayDelta: -300, rechargeDelta: 400),
                     flags: .manaFree, partId: "grip"),
            WandPart(partType: .emitter, tier: 0,
                     statDeltas: WandStatDeltas(manaRegenDelta: 2, spreadDelta: -1),
                     flags: .noSpread, partId: "emitter")
        ]
        run.testSetCarriedParts(parts.reversed())
        XCTAssertNil(run.wands[0].installedParts)

        XCTAssertEqual(assemble(&run), .assembled)

        let installed = try XCTUnwrap(run.wands[0].installedParts)
        XCTAssertEqual(installed.inSlotOrder, parts.map(\.saveState))
        XCTAssertEqual([installed.core, installed.grip, installed.emitter], installed.inSlotOrder)
        XCTAssertEqual(installed.parts, parts)
        XCTAssertNil(run.wands[1].installedParts)
    }

    func testRecordSurvivesSpellEdits() throws {
        var run = try sanctuary()
        XCTAssertEqual(assemble(&run), .assembled)
        let installed = record(core, grip, emitter)

        XCTAssertEqual(run.placeSpellInActiveWand(spell("a"), at: 0), .applied)
        XCTAssertEqual(run.wands[0].installedParts, installed)
        var moved = run.wands[0].slots
        moved.swapAt(0, 1)
        XCTAssertEqual(run.commitActiveWandSlots(moved), .applied)
        XCTAssertEqual(run.wands[0].installedParts, installed)
        moved[1] = nil
        XCTAssertEqual(run.commitActiveWandSlots(moved), .applied)
        XCTAssertEqual(run.cycleActiveWandSlot(by: 1), .applied)
        XCTAssertEqual(run.wands[0].installedParts, installed)
    }

    func testRecordSurvivesFasterManaRegenTakenBeforeAssembly() throws {
        var run = try sanctuary(perks: [.fasterManaRegen])
        XCTAssertEqual(assemble(&run), .assembled)
        XCTAssertEqual(run.wands[0].installedParts, record(core, grip, emitter))

        run.reapplyActivePerks()

        XCTAssertEqual(run.wands[0].installedParts, record(core, grip, emitter))
    }

    func testRecordSurvivesFasterManaRegenTakenAfterAssembly() throws {
        var run = try sanctuary()
        XCTAssertEqual(assemble(&run), .assembled)

        XCTAssertTrue(run.selectPerk(.fasterManaRegen))
        run.reapplyActivePerks()

        XCTAssertEqual(run.wands[0].installedParts, record(core, grip, emitter))
    }

    func testRecordSurvivesLevelTransition() throws {
        var run = try sanctuary()
        XCTAssertEqual(assemble(&run), .assembled)

        let next = try XCTUnwrap(run.exitSanctuary())

        XCTAssertEqual(next.wands[0].installedParts, record(core, grip, emitter))
    }

    func testBoughtWandHasNoRecord() throws {
        var run = try sanctuary()
        XCTAssertEqual(assemble(&run), .assembled)
        guard case .inSanctuary(let visit) = run.sanctuaryState else { return XCTFail("not in a sanctuary") }
        let offer = try XCTUnwrap(visit.shopInventory.offers.first { $0.kind == .wand })
        run.testSetRunGold(offer.price)

        XCTAssertEqual(run.purchaseSanctuaryOffer(offer.id), .success(offer: offer))

        XCTAssertNil(run.wands[0].installedParts)
    }

    func testReassemblyReplacesTheRecord() throws {
        var run = try sanctuary()
        let spareEmitter = WandPart(partType: .emitter, tier: 2, partId: "spare-emitter")
        run.testSetCarriedParts(carried + [spareEmitter])
        XCTAssertEqual(assemble(&run), .assembled)

        XCTAssertEqual(run.assembleWand(coreId: "spare-core", gripId: "spare-grip", emitterId: "spare-emitter"),
                       .assembled)

        XCTAssertEqual(run.wands[0].installedParts, record(spareCore, spareGrip, spareEmitter))
    }

    func testSessionDigestWithoutRecordIsUnchanged() throws {
        var run = try sanctuary()
        XCTAssertEqual(run.sessionDigest, unrecordedDigest(run))

        run.testSetCarriedParts([])

        XCTAssertEqual(run.sessionDigest, unrecordedDigest(run), "carried parts are not folded")
    }

    /// Pins the record layout: negative deltas are folded sign-extended.
    func testSessionDigestFoldsTheRecordLayout() throws {
        var run = try sanctuary()
        let part = WandPart.SaveState(
            partType: .emitter, tier: 3,
            statDeltas: WandStatDeltas(capacityDelta: -1, castDelayDelta: -2, rechargeDelta: 3,
                                       manaMaxDelta: -4, manaRegenDelta: 5, spreadDelta: -6),
            flags: .noSpread, partId: "ab")
        run.wands[0].installedParts = InstalledWandParts(core: part, grip: part, emitter: part)
        let partWords: [UInt64] = [2, 3,
                                   0xFFFF_FFFF_FFFF_FFFF, 0xFFFF_FFFF_FFFF_FFFE, 3,
                                   0xFFFF_FFFF_FFFF_FFFC, 5, 0xFFFF_FFFF_FFFF_FFFA,
                                   4, 2, 0x61, 0x62]
        let words: [UInt64] = [0xFF, 0] + partWords + partWords + partWords

        XCTAssertEqual(run.sessionDigest, words.reduce(unrecordedDigest(run), fnv1aAppendWord))
    }

    func testSessionDigestSeparatesRecordsDifferingInOneField() throws {
        var run = try sanctuary()
        func digest(tier: UInt8 = 1, spreadDelta: Int8 = 0, flags: WandPartFlags = [],
                    partId: String = "emitter") -> UInt64 {
            let changed = WandPart.SaveState(partType: .emitter, tier: tier,
                                             statDeltas: WandStatDeltas(spreadDelta: spreadDelta),
                                             flags: flags, partId: partId)
            run.wands[0].installedParts = InstalledWandParts(core: core.saveState, grip: grip.saveState,
                                                             emitter: changed)
            return run.sessionDigest
        }

        let digests = [unrecordedDigest(run), digest(), digest(tier: 2), digest(spreadDelta: -1),
                       digest(flags: .manaFree), digest(partId: "emitteR")]

        XCTAssertEqual(Set(digests).count, digests.count)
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
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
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

/// Persistence of carried wand parts and assembled wands' installed-part
/// records: the optional wand-parts block of the run save (header flag bit 6).
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class WandPartSaveTests: XCTestCase {
    private let codec = SaveCodec()

    private let core = WandPart(partType: .core, tier: 2, partId: "core")
    private let grip = WandPart(partType: .grip, tier: 1, partId: "grip")
    private let emitter = WandPart(partType: .emitter, tier: 1, partId: "emitter")

    /// Every tier, positive and negative deltas, flags, a repeated id and a
    /// decomposed non-ASCII id, in an order no sort would produce.
    private let variedParts: [WandPart] = [
        WandPart(partType: .emitter, tier: 2,
                 statDeltas: WandStatDeltas(capacityDelta: -2, castDelayDelta: -300, rechargeDelta: 400,
                                            manaMaxDelta: -100, manaRegenDelta: 127, spreadDelta: -128),
                 flags: WandPartFlags.allKnown, partId: "twin"),
        WandPart(partType: .core, tier: 0,
                 statDeltas: WandStatDeltas(capacityDelta: 127, castDelayDelta: 32767, rechargeDelta: -32768,
                                            manaMaxDelta: 5, manaRegenDelta: -3, spreadDelta: 7),
                 flags: [.manaFree, .chainCast], partId: "twin"),
        WandPart(partType: .grip, tier: 1, partId: "gre\u{0301}p-\u{706B}")
    ]

    private var fullPouch: [WandPart] {
        (0..<CaveRun.maxCarriedParts).map {
            WandPart(partType: WandPartType.allCases[$0 % 3], tier: UInt8($0 % 3), partId: "part-\($0 % 20)")
        }
    }

    // MARK: - Helpers

    private func saveState(of run: CaveRun) throws -> RunSaveState {
        let wandRuntimes = run.wands.indices.map { index in
            WandController(wand: run.wands[index], manaPool: ManaPool(),
                           seed: run.seed, wandIndex: index).saveRuntimeState()
        }
        return try XCTUnwrap(run.makeSaveState(wandRuntime: wandRuntimes))
    }

    private func encoded(_ run: CaveRun) throws -> [UInt8] {
        try codec.encodeRun(try saveState(of: run))
    }

    /// Save and restore through the canonical codec.
    private func roundTrip(_ run: CaveRun) throws -> CaveRun {
        try CaveRun.restore(from: try codec.decodeRun(try encoded(run)))
    }

    private func levelRun() throws -> CaveRun {
        try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
    }

    private func sanctuaryRun(perks: [PerkType] = []) throws -> CaveRun {
        var run = try levelRun()
        for perk in perks {
            XCTAssertTrue(run.selectPerk(perk))
        }
        XCTAssertTrue(run.requestLevelComplete())
        return try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
    }

    /// A sanctuary run whose active wand was assembled from `core`, `grip` and
    /// `emitter`.
    private func assembledRun(perks: [PerkType] = []) throws -> CaveRun {
        var run = try sanctuaryRun(perks: perks)
        run.testSetCarriedParts([core, grip, emitter])
        XCTAssertEqual(run.assembleWand(coreId: "core", gripId: "grip", emitterId: "emitter"), .assembled)
        return run
    }

    private var record: InstalledWandParts {
        InstalledWandParts(core: core.saveState, grip: grip.saveState, emitter: emitter.saveState)
    }

    private func wand(_ base: WandSaveState, recording record: InstalledWandParts?) -> WandSaveState {
        WandSaveState(capacity: base.capacity, activeSlotIndex: base.activeSlotIndex,
                      castDelayTicks: base.castDelayTicks, rechargeTimeTicks: base.rechargeTimeTicks,
                      manaMax: base.manaMax, manaRegenPerTick: base.manaRegenPerTick,
                      spreadDegrees: base.spreadDegrees, slots: base.slots, installedParts: record)
    }

    private func idBytes(_ parts: [WandPart]) -> [[UInt8]] {
        parts.map { Array($0.partId.utf8) }
    }

    private func part(_ partType: WandPartType, tier: UInt8 = 1, flags: UInt8 = 0,
                      id: String = "p") -> WandPart.SaveState {
        WandPart.SaveState(partType: partType, tier: tier, statDeltas: .zero,
                           flags: WandPartFlags(rawValue: flags), partId: id)
    }

    // MARK: Block bytes

    /// One part entry with zero deltas.
    private func entry(type: UInt8, tier: UInt8 = 1, flags: UInt8 = 0, id: [UInt8] = [0x70]) -> [UInt8] {
        [type, tier, 0, 0, 0, 0, 0, 0, 0, 0, flags,
         UInt8(truncatingIfNeeded: id.count), UInt8(truncatingIfNeeded: id.count >> 8)] + id
    }

    /// A wand-parts block; `records` holds one value per loadout wand.
    private func block(carried: [[UInt8]] = [], records: [[[UInt8]]?] = [nil, nil]) -> [UInt8] {
        var bytes: [UInt8] = [UInt8(carried.count), 0, 0, 0]
        bytes += carried.flatMap { $0 }
        for record in records {
            bytes += record.map { [1] + $0.flatMap { $0 } } ?? [0]
        }
        return bytes
    }

    private var validRecord: [[UInt8]] {
        [entry(type: 0), entry(type: 1), entry(type: 2)]
    }

    /// A save with no wand parts, then `block` behind the flag, resealed.
    private func file(appending block: [UInt8], flagged: Bool = true) throws -> [UInt8] {
        let base = try codec.encodeRun(try saveState(of: try levelRun()))
        return editingRunContent(base) {
            if flagged { $0[6] |= UInt8(SaveCodec.wandPartsBlockFlag) }
            $0 += block
        }
    }

    private func assertThrows(_ expected: SaveError, _ label: String,
                              file: StaticString = #filePath, line: UInt = #line,
                              _ body: () throws -> Void) {
        XCTAssertThrowsError(try body(), label, file: file, line: line) { error in
            XCTAssertEqual(error as? SaveError, expected, label, file: file, line: line)
        }
    }

    private func assertDecodeRejects(_ expected: SaveError, _ block: [UInt8], _ label: String = "decode",
                                     file path: StaticString = #filePath, line: UInt = #line) throws {
        let bytes = try file(appending: block)
        assertThrows(expected, label, file: path, line: line) { _ = try codec.decodeRun(bytes) }
    }

    /// Both the encoder and restore reject a state holding `carried`, and one
    /// whose first wand records `record`.
    private func assertStateRejected(_ expected: SaveError, carried: [WandPart.SaveState] = [],
                                     record: InstalledWandParts? = nil,
                                     file: StaticString = #filePath, line: UInt = #line) throws {
        let base = try saveState(of: try levelRun())
        var wands = base.wands
        wands[0] = wand(wands[0], recording: record)
        let state = withModifiedState(base, wands: wands, carriedParts: carried)
        assertThrows(expected, "encode", file: file, line: line) { _ = try codec.encodeRun(state) }
        assertThrows(expected, "restore", file: file, line: line) { _ = try CaveRun.restore(from: state) }
    }

    // MARK: - Round trips

    func testLevelAndSanctuarySavesRestoreCarriedParts() throws {
        for carried in [[], variedParts, fullPouch] {
            for (kind, start) in [("level", try levelRun()), ("sanctuary", try sanctuaryRun())] {
                var run = start
                run.testSetCarriedParts(carried)
                let restored = try roundTrip(run)
                XCTAssertEqual(restored.carriedParts, carried, "\(kind), \(carried.count) parts")
                XCTAssertEqual(idBytes(restored.carriedParts), idBytes(carried), kind)
                XCTAssertEqual(restored.sanctuaryState, run.sanctuaryState, kind)
            }
        }
    }

    func testAssembledWandKeepsRecordAndStatsAcrossSave() throws {
        let run = try assembledRun()
        let restored = try roundTrip(run)
        XCTAssertEqual(restored.wands, run.wands)
        XCTAssertEqual(restored.wands[0].installedParts, record)
        XCTAssertNil(restored.wands[1].installedParts)
    }

    /// Holds only inside the sanctuary: leaving it replaces the run seed.
    func testComposingTheRestoredRecordGivesTheSavedBaseStats() throws {
        for perks in [[], [PerkType.fasterManaRegen]] {
            let saved = try codec.decodeRun(try encoded(try assembledRun(perks: perks)))
            let restored = try CaveRun.restore(from: saved)
            let parts = try XCTUnwrap(restored.wands[0].installedParts).parts
            let composed = WandSaveState(fromWand: WandComposer.composeWand(parts: parts,
                                                                           baseSeed: restored.seed))
            let base = saved.wands[0]
            XCTAssertEqual(composed.capacity, base.capacity, "\(perks)")
            XCTAssertEqual(composed.castDelayTicks, base.castDelayTicks, "\(perks)")
            XCTAssertEqual(composed.rechargeTimeTicks, base.rechargeTimeTicks, "\(perks)")
            XCTAssertEqual(composed.manaMax, base.manaMax, "\(perks)")
            XCTAssertEqual(composed.spreadDegrees, base.spreadDegrees, "\(perks)")
            XCTAssertEqual(composed.manaRegenPerTick, base.manaRegenPerTick, "\(perks)")
        }
    }

    func testStatesRoundTripWithIdenticalBytes() throws {
        let plain = try saveState(of: try levelRun())
        let recorded = wand(plain.wands[0], recording: record)
        let second = wand(plain.wands[1], recording: record)
        let carried = variedParts.map(\.saveState)
        let cases: [(String, RunSaveState, Bool)] = [
            ("no parts", plain, false),
            ("carried only", withModifiedState(plain, carriedParts: carried), true),
            ("record on the first wand", withModifiedState(plain, wands: [recorded, plain.wands[1]]), true),
            ("record on the second wand", withModifiedState(plain, wands: [plain.wands[0], second]), true),
            ("both records", withModifiedState(plain, wands: [recorded, second]), true),
            ("carried and record",
             withModifiedState(plain, wands: [recorded, plain.wands[1]], carriedParts: carried), true)
        ]
        for (label, state, hasBlock) in cases {
            let bytes = try codec.encodeRun(state)
            XCTAssertEqual(UInt16(bytes[6]) & SaveCodec.wandPartsBlockFlag != 0, hasBlock, label)
            let decoded = try codec.decodeRun(bytes)
            XCTAssertEqual(decoded, state, label)
            XCTAssertEqual(try codec.encodeRun(decoded), bytes, label)
        }
    }

    func testBlockFollowsCreatureRelationsAndRerolledSanctuary() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 512, height: 256, level: 1)
        let origin = run.character.position
        XCTAssertNotNil(run.addCreature(kind: .crawler, at: CellPosition(x: origin.x + 8, y: origin.y)))
        run.testMutateCreature(at: run.creatures.count - 1) { $0.provoked = true }
        let base = try saveState(of: run)
        let sanctuary = SanctuarySaveState(
            level: base.level + 1,
            enteredAtTick: base.tick,
            generationSeed: base.seed,
            offers: [SanctuaryOfferSaveState(price: 25, payload: .spell(blueprintId: "firebolt"))],
            perkChoice: SanctuaryPerkChoice(offers: [.fireImmunity, .maxHealth, .goldMagnet], taken: nil),
            rerollIndex: 1)
        let state = withModifiedState(base, wands: [wand(base.wands[0], recording: record), base.wands[1]],
                                      sanctuary: sanctuary, carriedParts: variedParts.map(\.saveState))
        let bytes = try codec.encodeRun(state)
        XCTAssertEqual(UInt16(bytes[6]),
                       SaveCodec.sanctuaryBlockFlag | SaveCodec.sanctuaryPerkChoiceFlag
                           | SaveCodec.sanctuaryOfferListFlag | SaveCodec.creatureRelationsBlockFlag
                           | SaveCodec.sanctuaryRerollFlag | SaveCodec.wandPartsBlockFlag)
        let decoded = try codec.decodeRun(bytes)
        XCTAssertEqual(decoded, state)
        XCTAssertEqual(try codec.encodeRun(decoded), bytes)
    }

    func testBlockBytesArePinned() throws {
        let carried = WandPart.SaveState(
            partType: .grip, tier: 2,
            statDeltas: WandStatDeltas(capacityDelta: -1, castDelayDelta: -2, rechargeDelta: 300,
                                       manaMaxDelta: -3, manaRegenDelta: 4, spreadDelta: -5),
            flags: [.alwaysCast, .noSpread], partId: "ab")
        let installed = InstalledWandParts(core: part(.core, tier: 0, id: "c"),
                                           grip: part(.grip, tier: 1, id: "g"),
                                           emitter: part(.emitter, tier: 2, id: "e"))
        var run = try levelRun()
        // The wand parts flag is pinned as the only one.
        run.clearCreatureRelations()
        let base = try saveState(of: run)
        let plain = try codec.encodeRun(base)
        let bytes = try codec.encodeRun(withModifiedState(
            base, wands: [wand(base.wands[0], recording: installed), base.wands[1]], carriedParts: [carried]))
        let expected: [UInt8] = [
            1, 0, 0, 0,
            1, 2, 0xFF, 0xFE, 0xFF, 0x2C, 0x01, 0xFD, 0x04, 0xFB, 0x05, 2, 0, 0x61, 0x62,
            1,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0x63,
            1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0x67,
            2, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0x65,
            0
        ]
        XCTAssertEqual(Array(runContent(bytes).suffix(expected.count)), expected)
        XCTAssertEqual(bytes.count, plain.count + expected.count)
        XCTAssertEqual(Array(bytes[4..<6]), [11, 0], "run format")
        XCTAssertEqual(UInt16(bytes[6]), SaveCodec.wandPartsBlockFlag)
    }

    func testLongestPartIdRoundTrips() throws {
        let parts = [part(.core, id: String(repeating: "x", count: RunSaveState.ValidationBounds.maxPartIdBytes))]
        let state = withModifiedState(try saveState(of: try levelRun()), carriedParts: parts)
        XCTAssertEqual(try codec.decodeRun(try codec.encodeRun(state)).carriedParts, parts)
    }

    // MARK: - Restored runs

    func testSessionDigestMatchesAfterRestoreAndFurtherTicks() throws {
        var sanctuary = try assembledRun()
        sanctuary.testSetCarriedParts(variedParts)
        XCTAssertEqual(try roundTrip(sanctuary).sessionDigest, sanctuary.sessionDigest)
        XCTAssertEqual(try encoded(try roundTrip(sanctuary)), try encoded(sanctuary))

        var run = try XCTUnwrap(sanctuary.exitSanctuary())
        var restored = try roundTrip(run)
        XCTAssertEqual(restored.sessionDigest, run.sessionDigest)
        for tick in 0..<30 {
            try run.advance(horizontal: 1, jump: tick % 10 == 0)
            try restored.advance(horizontal: 1, jump: tick % 10 == 0)
            XCTAssertEqual(restored.sessionDigest, run.sessionDigest, "tick \(tick)")
        }
    }

    func testPartIdAloneChangesTheDigestOfTwoAssembliesOfOneSave() throws {
        let otherCore = WandPart(partType: .core, tier: core.tier, statDeltas: core.statDeltas,
                                 flags: core.flags, partId: "core-b")
        var run = try sanctuaryRun()
        run.testSetCarriedParts([core, otherCore, grip, emitter])
        let state = try codec.decodeRun(try encoded(run))
        var first = try CaveRun.restore(from: state)
        var second = try CaveRun.restore(from: state)
        XCTAssertEqual(first.sessionDigest, second.sessionDigest)
        XCTAssertEqual(first.assembleWand(coreId: "core", gripId: "grip", emitterId: "emitter"), .assembled)
        XCTAssertEqual(second.assembleWand(coreId: "core-b", gripId: "grip", emitterId: "emitter"), .assembled)
        XCTAssertNotEqual(first.sessionDigest, second.sessionDigest)
    }

    func testRecordAndCarriedPartsSurviveALevelTransitionAfterLoad() throws {
        var sanctuary = try assembledRun()
        sanctuary.testSetCarriedParts(variedParts)
        var restored = try roundTrip(sanctuary)
        var level = try XCTUnwrap(restored.exitSanctuary())
        level = try roundTrip(level)
        XCTAssertTrue(level.requestLevelComplete())
        var next = try XCTUnwrap(level.nextLevel(unlockedSpellIds: []))
        let after = try XCTUnwrap(next.exitSanctuary())
        XCTAssertEqual(after.wands[0].installedParts, record)
        XCTAssertEqual(after.carriedParts, variedParts)
    }

    // MARK: - Rejections

    func testMoreThanTwentyFourCarriedPartsAreRejectedOnEveryPath() throws {
        let expected = SaveError.oversizedCount(field: .carriedParts, declared: 25, limit: 24)
        try assertStateRejected(expected, carried: Array(repeating: part(.core), count: 25))
        try assertDecodeRejects(expected, block(carried: Array(repeating: entry(type: 0), count: 25)))
    }

    func testUnknownPartTypeIsRejected() throws {
        let expected = SaveError.invalidGameplayField(.wandPartType)
        try assertDecodeRejects(expected, block(carried: [entry(type: 3)]), "carried")
        try assertDecodeRejects(expected, block(records: [[entry(type: 0), entry(type: 3), entry(type: 2)], nil]),
                                "installed")
    }

    func testTierAboveMaximumIsRejectedOnEveryPath() throws {
        let expected = SaveError.invalidGameplayField(.wandPartTier)
        try assertStateRejected(expected, carried: [part(.core, tier: 3)])
        try assertStateRejected(expected, record: InstalledWandParts(
            core: part(.core), grip: part(.grip, tier: 3), emitter: part(.emitter)))
        try assertDecodeRejects(expected, block(carried: [entry(type: 0, tier: 3)]), "carried")
        try assertDecodeRejects(expected, block(records: [[entry(type: 0), entry(type: 1, tier: 3),
                                                           entry(type: 2)], nil]), "installed")
    }

    func testUnknownFlagBitsAreRejectedOnEveryPath() throws {
        let expected = SaveError.invalidGameplayField(.wandPartFlags)
        try assertStateRejected(expected, carried: [part(.core, flags: 0x10)])
        try assertStateRejected(expected, record: InstalledWandParts(
            core: part(.core), grip: part(.grip), emitter: part(.emitter, flags: 0x80)))
        try assertDecodeRejects(expected, block(carried: [entry(type: 0, flags: 0x10)]), "carried")
        try assertDecodeRejects(expected, block(records: [[entry(type: 0), entry(type: 1),
                                                           entry(type: 2, flags: 0x80)], nil]), "installed")
    }

    func testPartIdOutsideItsLengthBoundsIsRejectedOnEveryPath() throws {
        let expected = SaveError.invalidGameplayField(.wandPartId)
        for length in [0, 65] {
            let id = String(repeating: "x", count: length)
            try assertStateRejected(expected, carried: [part(.core, id: id)])
            try assertStateRejected(expected, record: InstalledWandParts(
                core: part(.core, id: id), grip: part(.grip), emitter: part(.emitter)))
            try assertDecodeRejects(expected, block(carried: [entry(type: 0, id: Array(id.utf8))]),
                                    "carried, \(length) bytes")
            try assertDecodeRejects(expected, block(records: [[entry(type: 0, id: Array(id.utf8)),
                                                               entry(type: 1), entry(type: 2)], nil]),
                                    "installed, \(length) bytes")
        }
    }

    func testPartIdThatIsNotUTF8IsRejected() throws {
        let expected = SaveError.invalidGameplayField(.wandPartId)
        try assertDecodeRejects(expected, block(carried: [entry(type: 0, id: [0xFF])]), "carried")
        try assertDecodeRejects(expected, block(records: [[entry(type: 0, id: [0xFF]), entry(type: 1),
                                                           entry(type: 2)], nil]), "installed")
    }

    func testInstalledPartOfTheWrongTypeIsRejectedOnEveryPath() throws {
        let expected = SaveError.invalidGameplayField(.installedPartSlot)
        let types: [[WandPartType]] = [[.grip, .grip, .emitter], [.core, .emitter, .emitter],
                                       [.core, .grip, .core]]
        for slots in types {
            try assertStateRejected(expected, record: InstalledWandParts(
                core: part(slots[0]), grip: part(slots[1]), emitter: part(slots[2])))
            try assertDecodeRejects(expected, block(records: [slots.map { entry(type: $0.rawValue) }, nil]),
                                    "\(slots)")
        }
    }

    func testRecordFlagOtherThanZeroOrOneIsRejected() throws {
        try assertDecodeRejects(.invalidGameplayField(.wandPartRecordFlag), [0, 0, 0, 0, 2, 0])
    }

    func testFlaggedBlockThatHoldsNothingIsRejected() throws {
        try assertDecodeRejects(.invalidGameplayField(.wandPartsEmpty), block())
    }

    func testTruncatedBlockIsRejected() throws {
        let whole = block(carried: [entry(type: 0)], records: [validRecord, nil])
        XCTAssertNoThrow(try codec.decodeRun(try file(appending: whole)))
        for length in [0, 3, 4, 5, 17, 18, 19, 33, whole.count - 1] {
            let bytes = try file(appending: Array(whole.prefix(length)))
            XCTAssertThrowsError(try codec.decodeRun(bytes), "\(length) bytes") { error in
                guard case SaveError.truncatedInput = error else {
                    XCTFail("Expected truncatedInput at \(length) bytes, got \(error)")
                    return
                }
            }
        }
    }

    func testContentBeyondTheBlocksTheFlagsSelectIsRejected() throws {
        let trailing = try file(appending: block(carried: [entry(type: 0)]) + [0])
        let unflagged = try file(appending: block(carried: [entry(type: 0)]), flagged: false)
        for (label, bytes) in [("trailing byte", trailing), ("block without the flag", unflagged)] {
            XCTAssertThrowsError(try codec.decodeRun(bytes), label) { error in
                guard case SaveError.payloadSizeMismatch = error else {
                    XCTFail("Expected payloadSizeMismatch for \(label), got \(error)")
                    return
                }
            }
        }
    }

    func testDamagedBlockByteFailsTheChecksum() throws {
        var bytes = try file(appending: block(carried: [entry(type: 0)]))
        bytes[bytes.count - SaveChecksum.byteCount - 3] ^= 0x01
        XCTAssertThrowsError(try codec.decodeRun(bytes)) { error in
            guard case SaveError.payloadChecksumMismatch = error else {
                XCTFail("Expected payloadChecksumMismatch, got \(error)")
                return
            }
        }
    }

    func testSanctuaryOfferWandWithARecordIsRejected() throws {
        let base = try saveState(of: try sanctuaryRun())
        let visit = try XCTUnwrap(base.sanctuary)
        var offers = visit.offers
        let index = try XCTUnwrap(offers.firstIndex {
            if case .wand = $0.payload { return true }
            return false
        })
        guard case .wand(let ordinal, let offered) = offers[index].payload else {
            return XCTFail("Expected a wand offer")
        }
        offers[index] = SanctuaryOfferSaveState(
            price: offers[index].price,
            payload: .wand(ordinal: ordinal, wand: wand(offered, recording: record)))
        let state = withModifiedState(base, sanctuary: SanctuarySaveState(
            level: visit.level, enteredAtTick: visit.enteredAtTick, generationSeed: visit.generationSeed,
            offers: offers, perkChoice: visit.perkChoice, rerollIndex: visit.rerollIndex))
        let expected = SaveError.invalidGameplayField(.sanctuaryOfferPayload)
        assertThrows(expected, "encode") { _ = try codec.encodeRun(state) }
        assertThrows(expected, "restore") { _ = try CaveRun.restore(from: state) }
    }
}

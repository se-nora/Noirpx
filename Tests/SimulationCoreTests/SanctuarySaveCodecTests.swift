import XCTest
import GamePresentation
@testable import SimulationCore

/// The optional sanctuary block of a v7 run save (header flag bit 0): layout,
/// round trip, and every decode refusal.
final class SanctuarySaveCodecTests: XCTestCase {
    private let codec = SaveCodec()

    // MARK: - Helpers

    private func makeBaseState() throws -> RunSaveState {
        var run = try CaveRun(seed: 0xDEADBEEF, width: 256, height: 128)
        for _ in 0..<10 {
            try run.advance(horizontal: 0, jump: false)
        }
        let runtimes = run.wands.map { wand in
            WandController.WandRuntimeState(
                manaCurrent: 0,
                cooldowns: Array(repeating: 0, count: Int(wand.capacity)),
                castState: .idle,
                nextSlotIndex: 0,
                rngState: 0,
                modifierQueue: [],
                pendingAimOffsets: []
            )
        }
        return try XCTUnwrap(run.makeSaveState(wandRuntime: runtimes))
    }

    private func wandOffer(index: Int = 3, price: Int = 70, slotBlueprintId: String = "firebolt") -> SanctuaryWandOfferSaveState {
        SanctuaryWandOfferSaveState(
            index: index,
            price: price,
            wand: WandSaveState(
                capacity: 3,
                activeSlotIndex: 0,
                castDelayTicks: 4,
                rechargeTimeTicks: 20,
                manaMax: 100,
                manaRegenPerTick: 1,
                spreadDegrees: 0,
                slots: [SpellSaveState(blueprintId: slotBlueprintId, cooldownRemaining: 0, modifierApplied: false), nil, nil]
            )
        )
    }

    /// A valid sanctuary block for `state`: its level plus one, entered at its tick, its seed.
    private func validBlock(for state: RunSaveState) -> SanctuarySaveState {
        SanctuarySaveState(
            level: state.level + 1,
            enteredAtTick: state.tick,
            generationSeed: state.seed,
            spellOffers: [
                SanctuarySpellOfferSaveState(blueprintId: "firebolt", price: 25),
                SanctuarySpellOfferSaveState(blueprintId: "waterjet", price: 40),
                SanctuarySpellOfferSaveState(blueprintId: "ice_shard", price: 90)
            ],
            wandOffer: wandOffer()
        )
    }

    /// The bytes of the sanctuary block alone, as the codec writes them.
    private func blockBytes(of state: RunSaveState, _ block: SanctuarySaveState) throws -> [UInt8] {
        let base = try codec.encodeRun(withModifiedState(state, sanctuary: nil))
        let flagged = try codec.encodeRun(withModifiedState(state, sanctuary: block))
        return Array(flagged[base.count...])
    }

    private func setU16(_ value: UInt16, in bytes: inout [UInt8], at offset: Int) {
        bytes[offset] = UInt8(truncatingIfNeeded: value)
        bytes[offset + 1] = UInt8(truncatingIfNeeded: value >> 8)
    }

    private func le(_ value: UInt64, bytes count: Int) -> [UInt8] {
        (0..<count).map { UInt8(truncatingIfNeeded: value >> (8 * UInt64($0))) }
    }

    private func le32(_ value: Int32) -> [UInt8] {
        le(UInt64(UInt32(bitPattern: value)), bytes: 4)
    }

    private func string(_ value: String) -> [UInt8] {
        le(UInt64(value.utf8.count), bytes: 2) + Array(value.utf8)
    }

    /// A wand entry as the codec writes it: capacity 3, firebolt in slot 0.
    private func wandEntry(slotBlueprintId: String = "firebolt") -> [UInt8] {
        [3, 0] + le32(4) + le32(20) + [100, 1] + le32(0) + [3]
            + [1] + string(slotBlueprintId) + le(0, bytes: 2) + [0, 0]
            + [0] + [0]
    }

    /// A raw block with every field spelled out so a test can break exactly one.
    private func rawBlock(
        level: Int32,
        enteredAtTick: UInt64,
        generationSeed: UInt64,
        declaredSpellCount: UInt8? = nil,
        spellOffers: [(String, Int32)] = [("firebolt", 25), ("waterjet", 40), ("ice_shard", 90)],
        wandPresent: UInt8 = 1,
        wandIndex: UInt8 = 3,
        wandPrice: Int32 = 70,
        wandSlotBlueprintId: String = "firebolt"
    ) -> [UInt8] {
        var bytes = le32(level) + le(enteredAtTick, bytes: 8) + le(generationSeed, bytes: 8)
        bytes.append(declaredSpellCount ?? UInt8(spellOffers.count))
        for (blueprintId, price) in spellOffers {
            bytes += string(blueprintId) + le32(price)
        }
        bytes.append(wandPresent)
        if wandPresent != 0 {
            bytes += [wandIndex] + le32(wandPrice) + wandEntry(slotBlueprintId: wandSlotBlueprintId)
        }
        return bytes
    }

    private func validRawBlock(for state: RunSaveState, _ configure: (inout RawBlockFields) -> Void = { _ in }) -> [UInt8] {
        var fields = RawBlockFields(level: Int32(state.level + 1), enteredAtTick: state.tick, generationSeed: state.seed)
        configure(&fields)
        return rawBlock(
            level: fields.level,
            enteredAtTick: fields.enteredAtTick,
            generationSeed: fields.generationSeed,
            declaredSpellCount: fields.declaredSpellCount,
            spellOffers: fields.spellOffers,
            wandPresent: fields.wandPresent,
            wandIndex: fields.wandIndex,
            wandPrice: fields.wandPrice,
            wandSlotBlueprintId: fields.wandSlotBlueprintId
        )
    }

    private struct RawBlockFields {
        var level: Int32
        var enteredAtTick: UInt64
        var generationSeed: UInt64
        var declaredSpellCount: UInt8?
        var spellOffers: [(String, Int32)] = [("firebolt", 25), ("waterjet", 40), ("ice_shard", 90)]
        var wandPresent: UInt8 = 1
        var wandIndex: UInt8 = 3
        var wandPrice: Int32 = 70
        var wandSlotBlueprintId = "firebolt"
    }

    /// `base` (a flag-0 save) with `block` appended, the sanctuary flag set and
    /// the payload size patched, so the block reader runs instead of the size check.
    private func flagged(_ base: [UInt8], block: [UInt8], flags: UInt16 = SaveCodec.sanctuaryBlockFlag) -> [UInt8] {
        var bytes = base + block
        setU16(flags, in: &bytes, at: 6)
        patchPayloadSize(&bytes)
        return bytes
    }

    private func patchPayloadSize(_ bytes: inout [UInt8]) {
        let size = UInt32(bytes.count - SaveCodec.headerByteCount)
        for index in 0..<4 {
            bytes[12 + index] = UInt8(truncatingIfNeeded: size >> (8 * UInt32(index)))
        }
    }

    private func assertDecodeThrows(
        _ bytes: [UInt8],
        file: StaticString = #filePath,
        line: UInt = #line,
        matching check: (SaveError) -> Bool
    ) {
        XCTAssertThrowsError(try codec.decodeRun(bytes), file: file, line: line) { error in
            guard let saveError = error as? SaveError, check(saveError) else {
                XCTFail("Unexpected error \(error)", file: file, line: line)
                return
            }
        }
    }

    private func assertInvalidField(_ bytes: [UInt8], _ field: SaveField, line: UInt = #line) {
        assertDecodeThrows(bytes, line: line) {
            if case .invalidGameplayField(field) = $0 { return true }
            return false
        }
    }

    // MARK: - Round trip

    func testSanctuaryBlockRoundTrip() throws {
        let state = try makeBaseState()
        let block = validBlock(for: state)
        let bytes = try codec.encodeRun(withModifiedState(state, sanctuary: block))

        XCTAssertEqual(UInt16(bytes[6]) | (UInt16(bytes[7]) << 8), SaveCodec.sanctuaryBlockFlag)
        let decoded = try codec.decodeRun(bytes)
        XCTAssertEqual(decoded.sanctuary, block)
        XCTAssertEqual(try codec.encodeRun(decoded), bytes)
    }

    func testSanctuaryBlockLayoutMatchesRawBytes() throws {
        let state = try makeBaseState()
        let block = validBlock(for: state)
        let written = try blockBytes(of: state, block)
        XCTAssertEqual(written, validRawBlock(for: state))
    }

    func testSoldWandOfferRoundTripsWithoutWand() throws {
        let state = try makeBaseState()
        let block = SanctuarySaveState(level: state.level + 1, enteredAtTick: 3, generationSeed: state.seed,
                                       spellOffers: [], wandOffer: nil)
        let bytes = try codec.encodeRun(withModifiedState(state, sanctuary: block))
        XCTAssertEqual(try codec.decodeRun(bytes).sanctuary, block)
    }

    func testSaveWithoutSanctuaryKeepsFlagZero() throws {
        let state = try makeBaseState()
        let bytes = try codec.encodeRun(state)
        XCTAssertEqual(UInt16(bytes[6]) | (UInt16(bytes[7]) << 8), 0)
        XCTAssertNil(try codec.decodeRun(bytes).sanctuary)
    }

    // MARK: - Block refusals

    func testDecodeRejectsSpellOfferCountAboveFive() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        let block = validRawBlock(for: state) { $0.declaredSpellCount = 6 }
        assertDecodeThrows(flagged(base, block: block)) {
            if case .oversizedCount(.sanctuarySpellOffers, 6, 5) = $0 { return true }
            return false
        }
    }

    func testDecodeRejectsUnknownSpellOfferBlueprint() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        let block = validRawBlock(for: state) { $0.spellOffers = [("no_such_spell", 25)] }
        assertDecodeThrows(flagged(base, block: block)) {
            if case .invalidBlueprintId("no_such_spell") = $0 { return true }
            return false
        }
    }

    func testDecodeRejectsUnknownWandOfferSlotBlueprint() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        let block = validRawBlock(for: state) { $0.wandSlotBlueprintId = "no_such_spell" }
        assertDecodeThrows(flagged(base, block: block)) {
            if case .invalidBlueprintId("no_such_spell") = $0 { return true }
            return false
        }
    }

    func testDecodeRejectsNegativeOfferPrice() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        assertInvalidField(flagged(base, block: validRawBlock(for: state) { $0.spellOffers = [("firebolt", -1)] }),
                           .sanctuaryOfferPrice)
        assertInvalidField(flagged(base, block: validRawBlock(for: state) { $0.wandPrice = -1 }),
                           .sanctuaryOfferPrice)
    }

    func testDecodeRejectsDuplicateSpellOffer() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        let block = validRawBlock(for: state) { $0.spellOffers = [("firebolt", 25), ("firebolt", 30)] }
        assertInvalidField(flagged(base, block: block), .sanctuaryOfferId)
    }

    func testDecodeRejectsWandOfferPresentByteTwo() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        var block = validRawBlock(for: state) { $0.wandPresent = 0 }
        block[block.count - 1] = 2
        assertInvalidField(flagged(base, block: block), .sanctuaryWandOffer)
    }

    func testDecodeRejectsWandOfferIndexSix() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        let block = validRawBlock(for: state) { $0.wandIndex = 6 }
        assertInvalidField(flagged(base, block: block), .sanctuaryWandOffer)
    }

    func testDecodeRejectsSanctuaryLevelMismatch() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        for level in [Int32(state.level), Int32(state.level + 2)] {
            assertInvalidField(flagged(base, block: validRawBlock(for: state) { $0.level = level }), .sanctuaryLevel)
        }
    }

    func testDecodeRejectsEnteredAtTickAfterTick() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        let block = validRawBlock(for: state) { $0.enteredAtTick = state.tick + 1 }
        assertInvalidField(flagged(base, block: block), .sanctuaryEnteredAtTick)
    }

    func testDecodeRejectsGenerationSeedMismatch() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        let block = validRawBlock(for: state) { $0.generationSeed = state.seed &+ 1 }
        assertInvalidField(flagged(base, block: block), .sanctuaryGenerationSeed)
    }

    func testDecodeRejectsSanctuaryBlockWithHardcore() throws {
        try assertSanctuaryBlockRefused(withModifiers: .hardcore)
    }

    func testDecodeRejectsSanctuaryBlockWithNoSanctuary() throws {
        try assertSanctuaryBlockRefused(withModifiers: .noSanctuary)
    }

    private func assertSanctuaryBlockRefused(withModifiers modifiers: RunModifiers, line: UInt = #line) throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(withModifiedState(state, modifiers: modifiers))
        assertInvalidField(flagged(base, block: validRawBlock(for: state)), .sanctuaryModifiers, line: line)
    }

    func testEncodeRejectsSanctuaryBlockWithModifiers() throws {
        let state = try makeBaseState()
        let block = validBlock(for: state)
        for modifiers in [RunModifiers.hardcore, .noSanctuary] {
            XCTAssertThrowsError(try codec.encodeRun(withModifiedState(state, modifiers: modifiers, sanctuary: block))) {
                guard case SaveError.invalidGameplayField(.sanctuaryModifiers) = $0 else {
                    return XCTFail("Unexpected error \($0)")
                }
            }
        }
    }

    // MARK: - Truncation, trailing bytes, flags

    func testDecodeRejectsTruncatedSanctuaryBlock() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        let block = validRawBlock(for: state)
        let full = flagged(base, block: block)
        XCTAssertNoThrow(try codec.decodeRun(full))

        // Every cut inside the block, with the payload-size header patched to
        // the cut so the block reader (not the payload-size check) sees it.
        for cut in base.count..<full.count {
            var bytes = Array(full[0..<cut])
            patchPayloadSize(&bytes)
            assertDecodeThrows(bytes) {
                if case .truncatedInput = $0 { return true }
                return false
            }
        }
    }

    func testFlaggedDecodeRejectsTrailingBytes() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        let block = validRawBlock(for: state)
        let bytes = flagged(base, block: block + [0])
        assertDecodeThrows(bytes) {
            if case .payloadSizeMismatch(bytes.count, bytes.count - 1) = $0 { return true }
            return false
        }
    }

    func testFlagZeroDecodeKeepsCurrentTailBehavior() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        var bytes = base + [0]
        patchPayloadSize(&bytes)
        // A flag-0 save has no tail check: the extra byte is not read.
        let decoded = try codec.decodeRun(bytes)
        XCTAssertNil(decoded.sanctuary)
        XCTAssertEqual(try codec.encodeRun(decoded), base)
    }

    func testUnknownFlagBitRejected() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        for flags: UInt16 in [0x0002, 0x8000, 0x0003] {
            var bytes = base
            setU16(flags, in: &bytes, at: 6)
            assertDecodeThrows(bytes) {
                if case .unsupportedFlags(flags) = $0 { return true }
                return false
            }
        }
    }

    func testFlaggedFileReadsAsNotContent() throws {
        let state = try makeBaseState()
        var bytes = try codec.encodeRun(state)
        setU16(0x0002, in: &bytes, at: 6)
        XCTAssertThrowsError(try codec.decodeRun(bytes)) {
            XCTAssertEqual(RunLoadFailureKind($0), .notContent)
        }
    }

    // MARK: - Related reader and id contracts

    func testLoadoutReaderStaysLenientForUnknownBlueprint() throws {
        let state = try makeBaseState()
        let first = try XCTUnwrap(state.wands.first)
        var slots = first.slots
        slots[0] = SpellSaveState(blueprintId: "no_such_spell", cooldownRemaining: 0, modifierApplied: false)
        let wand = WandSaveState(
            capacity: first.capacity,
            activeSlotIndex: first.activeSlotIndex,
            castDelayTicks: first.castDelayTicks,
            rechargeTimeTicks: first.rechargeTimeTicks,
            manaMax: first.manaMax,
            manaRegenPerTick: first.manaRegenPerTick,
            spreadDegrees: first.spreadDegrees,
            slots: slots
        )
        let bytes = try codec.encodeRun(withModifiedState(state, wands: [wand] + state.wands.dropFirst()))
        let decoded = try codec.decodeRun(bytes)
        XCTAssertEqual(decoded.wands.first?.slots.first??.blueprintId, "no_such_spell")
    }

    func testEveryStandardRecipeIdResolvesAsBlueprint() {
        let ids = RecipeRegistry.blueprintById.keys.sorted()
        XCTAssertFalse(ids.isEmpty)
        for seed in UInt64(1)...20 {
            let inventory = SanctuaryShopGenerator.generate(seed: seed, level: Int(seed % 7), unlockedSpellIds: ids)
            XCTAssertTrue(SanctuarySaveState.maximumSpellOffers >= inventory.spellOffers.count)
            for offer in inventory.spellOffers {
                XCTAssertTrue(offer.id.hasPrefix("spell:"))
                let blueprintId = String(offer.id.dropFirst("spell:".count))
                XCTAssertNotNil(RecipeRegistry.blueprintById[blueprintId], offer.id)
                XCTAssertEqual(offer.spell?.blueprint.id, blueprintId)
            }
            if let wandOffer = inventory.wandOffer {
                XCTAssertEqual(wandOffer.id, "wand:\(inventory.spellOffers.count)")
                XCTAssertTrue((0...SanctuarySaveState.maximumSpellOffers).contains(inventory.spellOffers.count))
            }
        }
    }
}

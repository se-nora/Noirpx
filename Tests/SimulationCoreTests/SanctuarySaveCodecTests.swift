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
            wandOffer: wandOffer(),
            perkChoice: SanctuaryPerkChoice(offers: [.fireImmunity, .maxHealth, .goldMagnet], taken: nil)
        )
    }

    /// The perk block `validBlock` writes: three offers (fireImmunity, maxHealth,
    /// goldMagnet by `PerkType.allCases` index), nothing taken.
    private static let defaultPerkBlock: [UInt8] = [3, 0, 2, 5, 0]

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
        wandSlotBlueprintId: String = "firebolt",
        perkBlock: [UInt8] = SanctuarySaveCodecTests.defaultPerkBlock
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
        return bytes + perkBlock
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
            wandSlotBlueprintId: fields.wandSlotBlueprintId,
            perkBlock: fields.perkBlock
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
        var perkBlock = SanctuarySaveCodecTests.defaultPerkBlock
    }

    /// `base` (a flag-0 save) with `block` appended, the sanctuary flag set and
    /// the payload size patched, so the block reader runs instead of the size check.
    private func flagged(
        _ base: [UInt8],
        block: [UInt8],
        flags: UInt16 = SaveCodec.sanctuaryBlockFlag | SaveCodec.sanctuaryPerkChoiceFlag
    ) -> [UInt8] {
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

        XCTAssertEqual(UInt16(bytes[6]) | (UInt16(bytes[7]) << 8), 0x0003)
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
                                       spellOffers: [], wandOffer: nil, perkChoice: .empty)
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
        block[block.count - 1 - Self.defaultPerkBlock.count] = 2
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
        for flags: UInt16 in [0x0002, 0x0004, 0x8000, 0x0007] {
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

    // MARK: - Perk choice helpers

    private func wandRuntimes(for run: CaveRun) -> [WandController.WandRuntimeState] {
        run.wands.map { wand in
            WandController.WandRuntimeState(
                manaCurrent: 0,
                cooldowns: Array(repeating: 0, count: wand.capacity),
                castState: .idle,
                nextSlotIndex: 0,
                rngState: 0,
                modifierQueue: [],
                pendingAimOffsets: []
            )
        }
    }

    /// A run that has just entered its first sanctuary.
    private func makeSanctuaryRun(seed: UInt64 = 42) throws -> CaveRun {
        var run = try CaveRun(seed: seed, width: 256, height: 128, level: 1)
        run.levelComplete = true
        return try XCTUnwrap(run.nextLevel(unlockedSpellIds: RecipeRegistry.standard.recipes.map { $0.id }))
    }

    private func saveState(of run: CaveRun) throws -> RunSaveState {
        try XCTUnwrap(run.makeSaveState(wandRuntime: wandRuntimes(for: run)))
    }

    /// Encodes, decodes and restores `run` through the byte format.
    private func roundTrip(_ run: CaveRun) throws -> CaveRun {
        try CaveRun.restore(from: codec.decodeRun(codec.encodeRun(saveState(of: run))))
    }

    private func perkChoice(of run: CaveRun) throws -> SanctuaryPerkChoice {
        guard case .inSanctuary(let visit) = run.sanctuaryState else {
            XCTFail("Expected a sanctuary run")
            throw XCTestError(.failureWhileWaiting)
        }
        return visit.perkChoice
    }

    /// The first seed whose first sanctuary offers `perk`.
    private func seedOffering(_ perk: PerkType) throws -> UInt64 {
        let seed = (1...500 as ClosedRange<UInt64>).first {
            SanctuaryPerkChoice.generate(seed: $0, level: 1, activePerks: []).offers.contains(perk)
        }
        return try XCTUnwrap(seed, "no seed in 1...500 offers \(perk)")
    }

    private func perkCode(_ perk: PerkType) -> UInt8 {
        UInt8(PerkType.allCases.firstIndex(of: perk)!)
    }

    /// The perk block the codec writes for `choice`.
    private func perkBlockBytes(_ choice: SanctuaryPerkChoice) -> [UInt8] {
        var bytes = [UInt8(choice.offers.count)] + choice.offers.map(perkCode)
        if let taken = choice.taken {
            bytes += [1, perkCode(taken)]
        } else {
            bytes.append(0)
        }
        return bytes
    }

    /// Decodes the base state holding `activePerks` with a raw sanctuary block
    /// carrying `perkBlock`, and checks the error against `check`.
    private func assertPerkBlockRefused(
        activePerks: [PerkType] = [],
        perkBlock: [UInt8],
        line: UInt = #line,
        matching check: (SaveError) -> Bool
    ) throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(withModifiedState(state, activePerks: activePerks))
        let block = validRawBlock(for: state) { $0.perkBlock = perkBlock }
        assertDecodeThrows(flagged(base, block: block), line: line, matching: check)
    }

    private func assertPerkBlockInvalid(
        activePerks: [PerkType] = [],
        perkBlock: [UInt8],
        _ field: SaveField,
        line: UInt = #line
    ) throws {
        try assertPerkBlockRefused(activePerks: activePerks, perkBlock: perkBlock, line: line) {
            if case .invalidGameplayField(field) = $0 { return true }
            return false
        }
    }

    // MARK: - Perk choice round trip

    func testOpenPerkChoiceRoundTrip() throws {
        var run = try makeSanctuaryRun()
        let choice = try perkChoice(of: run)
        XCTAssertTrue(choice.isOpen)
        let bytes = try codec.encodeRun(saveState(of: run))
        XCTAssertEqual(UInt16(bytes[6]) | (UInt16(bytes[7]) << 8), 0x0003)
        XCTAssertEqual(Array(bytes.suffix(perkBlockBytes(choice).count)), perkBlockBytes(choice))

        var restored = try CaveRun.restore(from: codec.decodeRun(bytes))
        XCTAssertEqual(try perkChoice(of: restored), choice)
        XCTAssertEqual(restored.takeSanctuaryPerk(choice.offers[0]), .taken(choice.offers[0]))
        XCTAssertEqual(run.takeSanctuaryPerk(choice.offers[0]), .taken(choice.offers[0]))
        XCTAssertEqual(restored.activePerks, run.activePerks)
    }

    func testTakenPerkChoiceRoundTripAndCannotRetake() throws {
        var run = try makeSanctuaryRun()
        let offers = try perkChoice(of: run).offers
        XCTAssertEqual(run.takeSanctuaryPerk(offers[0]), .taken(offers[0]))
        let taken = try perkChoice(of: run)

        var restored = try roundTrip(run)
        XCTAssertEqual(try perkChoice(of: restored), taken)
        XCTAssertEqual(restored.activePerks, run.activePerks)
        XCTAssertTrue(restored.activePerks.contains(offers[0]))
        XCTAssertEqual(restored.takeSanctuaryPerk(offers[1]), .alreadyTaken)
        XCTAssertEqual(restored.takeSanctuaryPerk(offers[0]), .alreadyTaken)
        XCTAssertEqual(try perkChoice(of: restored), taken)
    }

    func testRestoredRunMatchesUnsavedControlAfterExitAnd100Ticks() throws {
        var control = try makeSanctuaryRun()
        let offers = try perkChoice(of: control).offers
        XCTAssertEqual(control.takeSanctuaryPerk(offers[0]), .taken(offers[0]))
        var restored = try roundTrip(control)
        XCTAssertEqual(restored.sessionDigest, control.sessionDigest)

        var controlNext = try XCTUnwrap(control.exitSanctuary())
        var restoredNext = try XCTUnwrap(restored.exitSanctuary())
        for _ in 0..<100 {
            try controlNext.advance(horizontal: 0, jump: false)
            try restoredNext.advance(horizontal: 0, jump: false)
        }
        XCTAssertEqual(restoredNext.activePerks, controlNext.activePerks)
        XCTAssertEqual(restoredNext.sessionDigest, controlNext.sessionDigest)
    }

    func testLevelSaveBytesUnchanged() throws {
        var run = try CaveRun(seed: 42, width: 256, height: 128, level: 1)
        for _ in 0..<5 { try run.advance(horizontal: 0, jump: false) }
        let bytes = try codec.encodeRun(saveState(of: run))
        XCTAssertEqual(UInt16(bytes[6]) | (UInt16(bytes[7]) << 8), 0, "a level save sets no flag")
        XCTAssertEqual(try codec.encodeRun(codec.decodeRun(bytes)), bytes)

        // The sanctuary save of the same state is that save plus the block: only
        // the flags, the payload size and the appended block differ.
        let state = try makeBaseState()
        let levelBytes = try codec.encodeRun(state)
        let block = validBlock(for: state)
        let sanctuaryBytes = try codec.encodeRun(withModifiedState(state, sanctuary: block))
        XCTAssertEqual(sanctuaryBytes, flagged(levelBytes, block: try blockBytes(of: state, block)))
    }

    func testLegacySanctuaryFlagOneLoadsWithRegeneratedOpenChoice() throws {
        let run = try makeSanctuaryRun()
        let choice = try perkChoice(of: run)
        let current = try codec.encodeRun(saveState(of: run))
        let perkBlock = perkBlockBytes(choice)
        XCTAssertEqual(Array(current.suffix(perkBlock.count)), perkBlock)

        var legacy = Array(current.dropLast(perkBlock.count))
        setU16(SaveCodec.sanctuaryBlockFlag, in: &legacy, at: 6)
        patchPayloadSize(&legacy)

        let decoded = try codec.decodeRun(legacy)
        XCTAssertEqual(decoded.sanctuary?.perkChoice, choice)
        XCTAssertTrue(try XCTUnwrap(decoded.sanctuary).perkChoice.isOpen)
        XCTAssertEqual(try CaveRun.restore(from: decoded).sessionDigest, run.sessionDigest)
        XCTAssertEqual(try codec.encodeRun(decoded), current,
                       "re-encoding writes flags 0x0003 and the perk block")
    }

    // MARK: - Perk block refusals

    func testDecodeRejectsUnknownPerkIndex() throws {
        let unknown = UInt8(PerkType.allCases.count)
        try assertPerkBlockInvalid(perkBlock: [1, unknown, 0], .perkType)
        try assertPerkBlockInvalid(perkBlock: [1, 0, 1, unknown], .perkType)
    }

    func testDecodeRejectsMoreThanThreeOffers() throws {
        try assertPerkBlockRefused(perkBlock: [4, 0, 2, 5, 7, 0]) {
            if case .oversizedCount(.sanctuaryPerkOffers, 4, 3) = $0 { return true }
            return false
        }
    }

    func testDecodeRejectsDuplicateOffers() throws {
        try assertPerkBlockInvalid(perkBlock: [2, 2, 2, 0], .sanctuaryPerkOffer)
    }

    func testDecodeRejectsTakenPerkNotActive() throws {
        try assertPerkBlockInvalid(perkBlock: [2, 0, 2, 1, 2], .sanctuaryPerkTaken)
    }

    func testDecodeRejectsTakenPerkNotOffered() throws {
        try assertPerkBlockInvalid(activePerks: [.goldMagnet], perkBlock: [2, 0, 2, 1, 5], .sanctuaryPerkTaken)
    }

    func testDecodeRejectsOfferedPerkAlreadyActive() throws {
        try assertPerkBlockInvalid(activePerks: [.fireImmunity], perkBlock: [3, 0, 2, 5, 0], .sanctuaryPerkOfferActive)
    }

    func testDecodeRejectsBadTakenPresenceByte() throws {
        try assertPerkBlockInvalid(perkBlock: [3, 0, 2, 5, 2], .sanctuaryPerkTaken)
    }

    func testDecodeRejectsTruncatedPerkBlock() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(withModifiedState(state, activePerks: [.maxHealth]))
        let perkBlock: [UInt8] = [2, 0, 2, 1, 2]
        let full = flagged(base, block: validRawBlock(for: state) { $0.perkBlock = perkBlock })
        XCTAssertNoThrow(try codec.decodeRun(full))
        for cut in (full.count - perkBlock.count)..<full.count {
            var bytes = Array(full[0..<cut])
            patchPayloadSize(&bytes)
            assertDecodeThrows(bytes) {
                if case .truncatedInput = $0 { return true }
                return false
            }
        }
    }

    func testPerkChoiceFlagWithoutSanctuaryFlagRejected() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        for block in [[UInt8](), validRawBlock(for: state)] {
            let bytes = flagged(base, block: block, flags: SaveCodec.sanctuaryPerkChoiceFlag)
            assertDecodeThrows(bytes) {
                if case .unsupportedFlags(SaveCodec.sanctuaryPerkChoiceFlag) = $0 { return true }
                return false
            }
        }
    }

    // MARK: - Faster mana regen across save, restore and exit

    func testFasterManaRegenSurvivesSaveRestoreExit() throws {
        let seed = try seedOffering(.fasterManaRegen)
        var control = try makeSanctuaryRun(seed: seed)
        XCTAssertEqual(control.takeSanctuaryPerk(.fasterManaRegen), .taken(.fasterManaRegen))
        var restored = try roundTrip(control)
        XCTAssertEqual(restored.wands[0].manaRegenPerTick, control.wands[0].manaRegenPerTick)
        XCTAssertEqual(restored.baseWandManaRegen, control.baseWandManaRegen)

        var controlNext = try XCTUnwrap(control.exitSanctuary())
        var restoredNext = try XCTUnwrap(restored.exitSanctuary())
        let base = try XCTUnwrap(controlNext.baseWandManaRegen.first)
        let boosted = FasterManaRegenEffect.boostedRegen(base)
        XCTAssertGreaterThan(boosted, base)
        XCTAssertGreaterThan(FasterManaRegenEffect.boostedRegen(boosted), boosted, "a second boost would show")

        XCTAssertEqual(controlNext.wands[0].manaRegenPerTick, boosted)
        XCTAssertEqual(restoredNext.wands[0].manaRegenPerTick, controlNext.wands[0].manaRegenPerTick)
        XCTAssertEqual(restoredNext.baseWandManaRegen, controlNext.baseWandManaRegen)
        XCTAssertEqual(restoredNext.wands[0].manaRegenPerTick, FasterManaRegenEffect.boostedRegen(restoredNext.baseWandManaRegen[0]))
        for _ in 0..<100 {
            try controlNext.advance(horizontal: 0, jump: false)
            try restoredNext.advance(horizontal: 0, jump: false)
        }
        XCTAssertEqual(restoredNext.sessionDigest, controlNext.sessionDigest)
    }

    func testRestoredFasterManaRegenThenSecondPerkKeepsSingleBoost() throws {
        let seed = try seedOffering(.fasterManaRegen)
        var run = try makeSanctuaryRun(seed: seed)
        XCTAssertEqual(run.takeSanctuaryPerk(.fasterManaRegen), .taken(.fasterManaRegen))
        var restored = try roundTrip(run)
        let base = restored.baseWandManaRegen[0]
        let boosted = FasterManaRegenEffect.boostedRegen(base)
        XCTAssertEqual(restored.wands[0].manaRegenPerTick, boosted)

        XCTAssertTrue(restored.selectPerk(.maxHealth))
        XCTAssertEqual(restored.wands[0].manaRegenPerTick, boosted)
        XCTAssertEqual(restored.baseWandManaRegen[0], base)

        var next = try XCTUnwrap(restored.exitSanctuary())
        XCTAssertEqual(next.wands[0].manaRegenPerTick, boosted)
        XCTAssertTrue(next.selectPerk(.goldMagnet))
        XCTAssertEqual(next.wands[0].manaRegenPerTick, boosted)
        XCTAssertEqual(next.baseWandManaRegen[0], base)
    }

    func testLevelSaveWandRegenIsPerkFree() throws {
        var run = try CaveRun(seed: 42, width: 256, height: 128, level: 1)
        let startingRegen = run.wands[0].manaRegenPerTick
        XCTAssertTrue(run.selectPerk(.fasterManaRegen))
        let boosted = run.wands[0].manaRegenPerTick
        XCTAssertGreaterThan(boosted, startingRegen, "the perk boosts the live wand")

        let state = try saveState(of: run)
        XCTAssertEqual(state.wands[0].manaRegenPerTick, startingRegen, "the save writes the perk-free value")
        let restored = try CaveRun.restore(from: codec.decodeRun(codec.encodeRun(state)))
        XCTAssertEqual(restored.wands[0].manaRegenPerTick, boosted, "a restore reapplies the perk once")
        XCTAssertEqual(restored.baseWandManaRegen, run.baseWandManaRegen)
    }

    func testNonRegenPerkSaveWritesReplacedWandRegenUntouched() throws {
        var run = try CaveRun(seed: 42, width: 256, height: 128, level: 1)
        XCTAssertTrue(run.selectPerk(.maxHealth))
        var replaced = run.wands[0]
        replaced.manaRegenPerTick = run.baseWandManaRegen[0] &+ 3
        run.wands[0] = replaced
        XCTAssertNotEqual(run.wands[0].manaRegenPerTick, run.baseWandManaRegen[0], "precondition")

        let state = try saveState(of: run)
        XCTAssertEqual(state.wands[0].manaRegenPerTick, replaced.manaRegenPerTick)
        XCTAssertEqual(run.wandsWithoutPerkRegen(), run.wands)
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

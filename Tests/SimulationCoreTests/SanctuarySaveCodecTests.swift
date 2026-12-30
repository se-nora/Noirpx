import WorldTestSupport
import XCTest
import GamePresentation
@testable import SimulationCore

/// The optional sanctuary block of a run save (header flag bit 0): layout,
/// round trip, and every decode refusal.
final class SanctuarySaveCodecTests: XCTestCase {
    private let codec = SaveCodec()

    // MARK: - Helpers

    /// A level state whose save sets no block flag: the byte builders below patch
    /// the header's flags, so a generated pack's relation state is cleared.
    private func makeBaseState() throws -> RunSaveState {
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        for _ in 0..<10 {
            try run.advance(horizontal: 0, jump: false)
        }
        for index in run.creatures.indices {
            run.testMutateCreature(at: index) {
                $0.packId = nil
                $0.provoked = false
                $0.lockedTargetId = nil
            }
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

    /// The wand `wandEntry` writes: capacity 3, `slotBlueprintId` in slot 0.
    private func offeredWand(slotBlueprintId: String = "firebolt") -> WandSaveState {
        WandSaveState(
            capacity: 3,
            activeSlotIndex: 0,
            castDelayTicks: 4,
            rechargeTimeTicks: 20,
            manaMax: 100,
            manaRegenPerTick: 1,
            spreadDegrees: 0,
            slots: [SpellSaveState(blueprintId: slotBlueprintId, cooldownRemaining: 0, modifierApplied: false), nil, nil]
        )
    }

    /// One offer of each kind, in kind order: the offers `defaultOfferBytes` writes.
    private func oneOfferOfEachKind() -> [SanctuaryOfferSaveState] {
        [
            SanctuaryOfferSaveState(price: 25, payload: .spell(blueprintId: "firebolt")),
            SanctuaryOfferSaveState(price: 70, payload: .wand(ordinal: 0, wand: offeredWand())),
            SanctuaryOfferSaveState(price: 40, payload: .flaskFill(ordinal: 0, fill: FlaskFill(material: .water, cells: 8))),
            SanctuaryOfferSaveState(price: 150, payload: .perk(.quickHands))
        ]
    }

    /// A valid sanctuary block for `state`: its level plus one, entered at its
    /// tick, its seed, `offers` (one of each kind by default).
    private func validBlock(for state: RunSaveState, offers: [SanctuaryOfferSaveState]? = nil) -> SanctuarySaveState {
        SanctuarySaveState(
            level: state.level + 1,
            enteredAtTick: state.tick,
            generationSeed: state.seed,
            offers: offers ?? oneOfferOfEachKind(),
            perkChoice: SanctuaryPerkChoice(offers: [.fireImmunity, .maxHealth, .goldMagnet], taken: nil)
        )
    }

    /// The perk block `validBlock` writes: three offers (fireImmunity, maxHealth,
    /// goldMagnet by `PerkType.allCases` index), nothing taken.
    private static let defaultPerkBlock: [UInt8] = [3, 0, 2, 5, 0]

    /// The bytes of the sanctuary block alone, as the codec writes them.
    private func blockBytes(of state: RunSaveState, _ block: SanctuarySaveState) throws -> [UInt8] {
        let base = runContent(try codec.encodeRun(withModifiedState(state, sanctuary: nil)))
        let flagged = runContent(try codec.encodeRun(withModifiedState(state, sanctuary: block)))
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

    /// A legacy raw block (no offer-list flag) with every field spelled out so a
    /// test can break exactly one: the spells, then the wand-present byte and wand.
    private func legacyRawBlock(
        level: Int32,
        enteredAtTick: UInt64,
        generationSeed: UInt64,
        declaredSpellCount: UInt8? = nil,
        spells: [(String, Int32)] = [("firebolt", 25), ("waterjet", 40), ("ice_shard", 90)],
        wandPresent: UInt8 = 1,
        wandIndex: UInt8 = 3,
        wandPrice: Int32 = 70,
        wandSlotBlueprintId: String = "firebolt",
        perkBlock: [UInt8] = SanctuarySaveCodecTests.defaultPerkBlock
    ) -> [UInt8] {
        var bytes = le32(level) + le(enteredAtTick, bytes: 8) + le(generationSeed, bytes: 8)
        bytes.append(declaredSpellCount ?? UInt8(spells.count))
        for (blueprintId, price) in spells {
            bytes += string(blueprintId) + le32(price)
        }
        bytes.append(wandPresent)
        if wandPresent != 0 {
            bytes += [wandIndex] + le32(wandPrice) + wandEntry(slotBlueprintId: wandSlotBlueprintId)
        }
        return bytes + perkBlock
    }

    private func validLegacyRawBlock(for state: RunSaveState, _ configure: (inout RawBlockFields) -> Void = { _ in }) -> [UInt8] {
        var fields = RawBlockFields(level: Int32(state.level + 1), enteredAtTick: state.tick, generationSeed: state.seed)
        configure(&fields)
        return legacyRawBlock(
            level: fields.level,
            enteredAtTick: fields.enteredAtTick,
            generationSeed: fields.generationSeed,
            declaredSpellCount: fields.declaredSpellCount,
            spells: fields.spells,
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
        var spells: [(String, Int32)] = [("firebolt", 25), ("waterjet", 40), ("ice_shard", 90)]
        var wandPresent: UInt8 = 1
        var wandIndex: UInt8 = 3
        var wandPrice: Int32 = 70
        var wandSlotBlueprintId = "firebolt"
        var perkBlock = SanctuarySaveCodecTests.defaultPerkBlock
    }

    // Encoded offers of the offer-list block: kind byte, price, then the payload.

    private func spellEntryBytes(_ blueprintId: String = "firebolt", price: Int32 = 25) -> [UInt8] {
        [SanctuaryShopItem.Kind.spell.rawValue] + le32(price) + string(blueprintId)
    }

    private func wandEntryBytes(ordinal: UInt8 = 0, price: Int32 = 70, slotBlueprintId: String = "firebolt") -> [UInt8] {
        [SanctuaryShopItem.Kind.wand.rawValue] + le32(price) + [ordinal] + wandEntry(slotBlueprintId: slotBlueprintId)
    }

    private func flaskFillEntryBytes(
        ordinal: UInt8 = 0,
        material: UInt8 = Material.water.rawValue,
        cells: UInt8 = 8,
        price: Int32 = 40
    ) -> [UInt8] {
        [SanctuaryShopItem.Kind.flaskFill.rawValue] + le32(price) + [ordinal, material, cells]
    }

    private func perkEntryBytes(_ perk: PerkType = .quickHands, price: Int32 = 150) -> [UInt8] {
        perkEntryBytes(code: perkCode(perk), price: price)
    }

    private func perkEntryBytes(code: UInt8, price: Int32 = 150) -> [UInt8] {
        [SanctuaryShopItem.Kind.perk.rawValue] + le32(price) + [code]
    }

    /// The offers `oneOfferOfEachKind` encodes to.
    private func defaultOfferBytes() -> [[UInt8]] {
        [spellEntryBytes(), wandEntryBytes(), flaskFillEntryBytes(), perkEntryBytes()]
    }

    /// An offer-list raw block (flag 0x0007) with every field spelled out so a
    /// test can break exactly one.
    private func rawOfferBlock(for state: RunSaveState, _ configure: (inout OfferBlockFields) -> Void = { _ in }) -> [UInt8] {
        var fields = OfferBlockFields(level: Int32(state.level + 1), enteredAtTick: state.tick,
                                      generationSeed: state.seed, offers: defaultOfferBytes())
        configure(&fields)
        var bytes = le32(fields.level) + le(fields.enteredAtTick, bytes: 8) + le(fields.generationSeed, bytes: 8)
        bytes.append(fields.declaredCount ?? UInt8(fields.offers.count))
        for offer in fields.offers {
            bytes += offer
        }
        return bytes + fields.perkBlock
    }

    private struct OfferBlockFields {
        var level: Int32
        var enteredAtTick: UInt64
        var generationSeed: UInt64
        var declaredCount: UInt8?
        /// One encoded kind, price and payload per offer.
        var offers: [[UInt8]]
        var perkBlock = SanctuarySaveCodecTests.defaultPerkBlock
    }

    /// `base` (a flag-0 save) with `block` appended to its content and the flags
    /// set, sealed again, so the block reader runs instead of the size or
    /// checksum check.
    private func flagged(
        _ base: [UInt8],
        block: [UInt8],
        flags: UInt16 = SaveCodec.sanctuaryBlockFlag | SaveCodec.sanctuaryPerkChoiceFlag | SaveCodec.sanctuaryOfferListFlag
    ) -> [UInt8] {
        editingRunContent(base) { bytes in
            bytes += block
            setU16(flags, in: &bytes, at: 6)
        }
    }

    /// `flagged` for a legacy block: by default the 0x0003 layout with its perk block.
    private func legacyFlagged(
        _ base: [UInt8],
        block: [UInt8],
        flags: UInt16 = SaveCodec.sanctuaryBlockFlag | SaveCodec.sanctuaryPerkChoiceFlag
    ) -> [UInt8] {
        flagged(base, block: block, flags: flags)
    }

    /// `base` carrying a valid block for `state` in each layout, both with the
    /// same header fields: the legacy 0x0003 block and the 0x0007 offer list.
    private func bothLayouts(
        _ base: [UInt8],
        for state: RunSaveState,
        level: Int32? = nil,
        enteredAtTick: UInt64? = nil,
        generationSeed: UInt64? = nil,
        trailing: [UInt8] = []
    ) -> [[UInt8]] {
        let legacy = validLegacyRawBlock(for: state) { fields in
            fields.level = level ?? fields.level
            fields.enteredAtTick = enteredAtTick ?? fields.enteredAtTick
            fields.generationSeed = generationSeed ?? fields.generationSeed
        }
        let offerList = rawOfferBlock(for: state) { fields in
            fields.level = level ?? fields.level
            fields.enteredAtTick = enteredAtTick ?? fields.enteredAtTick
            fields.generationSeed = generationSeed ?? fields.generationSeed
        }
        return [legacyFlagged(base, block: legacy + trailing), flagged(base, block: offerList + trailing)]
    }

    /// `rawOfferBlock(for:_:)` flagged onto the encoded `state` (holding
    /// `activePerks`), with `offers` in place of the default list.
    private func offerListBytes(
        _ state: RunSaveState,
        activePerks: [PerkType] = [],
        offers: [[UInt8]],
        declaredCount: UInt8? = nil
    ) throws -> [UInt8] {
        let base = try codec.encodeRun(withModifiedState(state, activePerks: activePerks))
        return flagged(base, block: rawOfferBlock(for: state) {
            $0.offers = offers
            $0.declaredCount = declaredCount
        })
    }

    private func flags(of bytes: [UInt8]) -> UInt16 {
        UInt16(bytes[6]) | (UInt16(bytes[7]) << 8)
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

        XCTAssertEqual(flags(of: bytes), 0x0007, "encode writes the offer-list layout")
        let decoded = try codec.decodeRun(bytes)
        XCTAssertEqual(decoded.sanctuary, block)
        XCTAssertEqual(try codec.encodeRun(decoded), bytes)
    }

    func testEachOfferKindRoundTripsAlone() throws {
        let state = try makeBaseState()
        let offers = oneOfferOfEachKind()
        XCTAssertEqual(offers.map(\.kind), SanctuaryShopItem.Kind.allCases)
        for offer in offers {
            let block = validBlock(for: state, offers: [offer])
            let bytes = try codec.encodeRun(withModifiedState(state, sanctuary: block))
            XCTAssertEqual(try codec.decodeRun(bytes).sanctuary, block, offer.offerId)
        }
    }

    func testFullThirteenOfferShopRoundTrips() throws {
        let state = try makeBaseState()
        let spellIds = Array(RecipeRegistry.blueprintById.keys.sorted().prefix(SanctuaryShopGenerator.maximumCount(of: .spell)))
        let spells = spellIds.map { SanctuaryOfferSaveState(price: 10, payload: .spell(blueprintId: $0)) }
        let wands = (0..<SanctuaryShopGenerator.wandCount).map {
            SanctuaryOfferSaveState(price: 200, payload: .wand(ordinal: $0, wand: offeredWand()))
        }
        let fills = [FlaskFill(material: .blood, cells: 1), FlaskFill(material: .acid, cells: 16)].enumerated().map {
            SanctuaryOfferSaveState(price: 30, payload: .flaskFill(ordinal: $0.offset, fill: $0.element))
        }
        let perks = [PerkType.extraLevitation, .quickHands, .glassCannon].map {
            SanctuaryOfferSaveState(price: 300, payload: .perk($0))
        }
        let offers = spells + wands + fills + perks
        XCTAssertEqual(offers.count, SanctuarySaveState.maximumOffers)

        let block = validBlock(for: state, offers: offers)
        let bytes = try codec.encodeRun(withModifiedState(state, sanctuary: block))
        XCTAssertEqual(try codec.decodeRun(bytes).sanctuary, block)
    }

    func testGeneratedShopOfEveryKindSurvivesCaveRunRestore() throws {
        let run = try makeSanctuaryRun()
        let shop = try shopInventory(of: run)
        XCTAssertEqual(Set(shop.offers.map(\.kind)), Set(SanctuaryShopItem.Kind.allCases))

        let restored = try roundTrip(run)
        XCTAssertEqual(try shopInventory(of: restored), shop)
        XCTAssertEqual(restored.sessionDigest, run.sessionDigest)
    }

    func testSanctuaryBlockLayoutMatchesRawBytes() throws {
        let state = try makeBaseState()
        let written = try blockBytes(of: state, validBlock(for: state))
        XCTAssertEqual(written, rawOfferBlock(for: state))
    }

    func testEmptyShopRoundTrips() throws {
        let state = try makeBaseState()
        let block = SanctuarySaveState(level: state.level + 1, enteredAtTick: 3, generationSeed: state.seed,
                                       offers: [], perkChoice: .empty)
        let bytes = try codec.encodeRun(withModifiedState(state, sanctuary: block))
        XCTAssertEqual(try codec.decodeRun(bytes).sanctuary, block)
    }

    func testSaveWithoutSanctuaryKeepsFlagZero() throws {
        let state = try makeBaseState()
        let bytes = try codec.encodeRun(state)
        XCTAssertEqual(flags(of: bytes), 0)
        XCTAssertNil(try codec.decodeRun(bytes).sanctuary)
    }

    // MARK: - Offer-list refusals

    func testDecodeRejectsMoreThanThirteenOffers() throws {
        let state = try makeBaseState()
        let bytes = try offerListBytes(state, offers: defaultOfferBytes(), declaredCount: 14)
        assertDecodeThrows(bytes) {
            if case .oversizedCount(.sanctuaryOffers, 14, 13) = $0 { return true }
            return false
        }
    }

    func testDecodeRejectsOffersOutOfKindOrder() throws {
        let state = try makeBaseState()
        for offers in [[wandEntryBytes(), spellEntryBytes()], [perkEntryBytes(), flaskFillEntryBytes()]] {
            try assertInvalidField(offerListBytes(state, offers: offers), .sanctuaryOfferKind)
        }
    }

    func testDecodeRejectsKindCountAboveGeneratorCount() throws {
        let state = try makeBaseState()
        let sixSpells = RecipeRegistry.blueprintById.keys.sorted().prefix(6).map { spellEntryBytes($0) }
        XCTAssertEqual(sixSpells.count, 6)
        let fourPerks = [PerkType.extraLevitation, .quickHands, .glassCannon, .bloodMoney].map { perkEntryBytes($0) }
        for offers in [sixSpells, fourPerks] {
            try assertInvalidField(offerListBytes(state, offers: offers), .sanctuaryOfferKind)
        }
    }

    func testDecodeRejectsDuplicateOfferIdsOfEveryKind() throws {
        let state = try makeBaseState()
        let duplicates = [
            [spellEntryBytes("firebolt", price: 25), spellEntryBytes("firebolt", price: 30)],
            [wandEntryBytes(ordinal: 1), wandEntryBytes(ordinal: 1, price: 90)],
            [flaskFillEntryBytes(ordinal: 0), flaskFillEntryBytes(ordinal: 0, material: Material.oil.rawValue)],
            [perkEntryBytes(.quickHands), perkEntryBytes(.quickHands, price: 200)]
        ]
        for offers in duplicates {
            try assertInvalidField(offerListBytes(state, offers: offers), .sanctuaryOfferId)
        }
    }

    func testDecodeRejectsNegativeOfferPriceOfEveryKind() throws {
        let state = try makeBaseState()
        for offer in [spellEntryBytes(price: -1), wandEntryBytes(price: -1),
                      flaskFillEntryBytes(price: -1), perkEntryBytes(price: -1)] {
            try assertInvalidField(offerListBytes(state, offers: [offer]), .sanctuaryOfferPrice)
        }
    }

    func testOfferPriceRangeIsZeroThroughInt32Max() throws {
        let state = try makeBaseState()
        for price in [Int32(0), .max] {
            XCTAssertNoThrow(try codec.decodeRun(offerListBytes(state, offers: [spellEntryBytes(price: price)])))
        }
        for price in [-1, Int(Int32.max) + 1] {
            let block = validBlock(for: state, offers: [SanctuaryOfferSaveState(price: price, payload: .spell(blueprintId: "firebolt"))])
            XCTAssertThrowsError(try codec.encodeRun(withModifiedState(state, sanctuary: block))) {
                guard case SaveError.invalidGameplayField(.sanctuaryOfferPrice) = $0 else {
                    return XCTFail("Unexpected error \($0)")
                }
            }
        }
    }

    func testDecodeRejectsUnknownSpellBlueprintInSpellOrWandSlot() throws {
        let state = try makeBaseState()
        for offer in [spellEntryBytes("no_such_spell"), wandEntryBytes(slotBlueprintId: "no_such_spell")] {
            try assertDecodeThrows(offerListBytes(state, offers: [offer])) {
                if case .invalidBlueprintId("no_such_spell") = $0 { return true }
                return false
            }
        }
    }

    func testDecodeRejectsWandOrdinalThreeOrMore() throws {
        let state = try makeBaseState()
        XCTAssertNoThrow(try codec.decodeRun(offerListBytes(state, offers: [wandEntryBytes(ordinal: 2)])))
        for ordinal: UInt8 in [3, 255] {
            try assertInvalidField(offerListBytes(state, offers: [wandEntryBytes(ordinal: ordinal)]), .sanctuaryOfferPayload)
        }
    }

    func testDecodeRejectsFlaskFillPayloadTheGeneratorCannotDraw() throws {
        let state = try makeBaseState()
        let accepted = [flaskFillEntryBytes(ordinal: 1), flaskFillEntryBytes(cells: 1), flaskFillEntryBytes(cells: 16)]
            + Flask.collectibleLiquids.map { flaskFillEntryBytes(material: $0.rawValue) }
        for offer in accepted {
            XCTAssertNoThrow(try codec.decodeRun(offerListBytes(state, offers: [offer])))
        }
        let refused = [
            flaskFillEntryBytes(ordinal: 2),
            flaskFillEntryBytes(material: Material.sand.rawValue),
            flaskFillEntryBytes(cells: 0),
            flaskFillEntryBytes(cells: 17)
        ]
        for offer in refused {
            try assertInvalidField(offerListBytes(state, offers: [offer]), .sanctuaryOfferPayload)
        }
    }

    func testDecodeRejectsCraftAnywhereOrFreeChoicePerkOffer() throws {
        let state = try makeBaseState()
        // `.fireImmunity` is in the default perk block's free choice.
        for perk in [PerkType.craftAnywhere, .fireImmunity] {
            try assertInvalidField(offerListBytes(state, offers: [perkEntryBytes(perk)]), .sanctuaryOfferPayload)
        }
    }

    func testDecodeRejectsShopPerkAlreadyActive() throws {
        let state = try makeBaseState()
        let bytes = try offerListBytes(state, activePerks: [.quickHands], offers: [perkEntryBytes(.quickHands)])
        assertInvalidField(bytes, .sanctuaryPerkOfferActive)
    }

    func testDecodeRejectsUnknownOfferKindByte() throws {
        let state = try makeBaseState()
        let unknownKind = UInt8(SanctuaryShopItem.Kind.allCases.count)
        for kind in [unknownKind, 255] {
            try assertInvalidField(offerListBytes(state, offers: [[kind] + le32(10)]), .sanctuaryOfferKind)
        }
    }

    func testDecodeRejectsUnknownFlaskFillMaterial() throws {
        let state = try makeBaseState()
        let raw = try XCTUnwrap((0...UInt8.max).first { Material(rawValue: $0) == nil })
        try assertDecodeThrows(offerListBytes(state, offers: [flaskFillEntryBytes(material: raw)])) {
            if case .unknownMaterial(raw) = $0 { return true }
            return false
        }
    }

    func testDecodeRejectsUnknownShopPerkCode() throws {
        let state = try makeBaseState()
        let unknown = UInt8(PerkType.allCases.count)
        try assertInvalidField(offerListBytes(state, offers: [perkEntryBytes(code: unknown)]), .perkType)
    }

    func testDecodeRejectsShopSpellIdThatIsNotUTF8() throws {
        let state = try makeBaseState()
        var entry = spellEntryBytes()
        entry[entry.count - 1] = 0xFF
        try assertInvalidField(offerListBytes(state, offers: [entry]), .sanctuaryOfferPayload)
    }

    // MARK: - Legacy block (no offer-list flag)

    /// The offers `validLegacyRawBlock` decodes to: its spells, then its wand as ordinal 0.
    private func legacyOffers() -> [SanctuaryOfferSaveState] {
        [("firebolt", 25), ("waterjet", 40), ("ice_shard", 90)].map {
            SanctuaryOfferSaveState(price: $0.1, payload: .spell(blueprintId: $0.0))
        } + [SanctuaryOfferSaveState(price: 70, payload: .wand(ordinal: 0, wand: offeredWand()))]
    }

    func testLegacyPerkChoiceBlockLoadsWithWandAsOrdinalZero() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        let decoded = try codec.decodeRun(legacyFlagged(base, block: validLegacyRawBlock(for: state)))
        let sanctuary = try XCTUnwrap(decoded.sanctuary)
        XCTAssertEqual(sanctuary.offers, legacyOffers())
        XCTAssertEqual(sanctuary.offers.last?.offerId, "wand:0", "the saved wand index 3 is dropped")
        XCTAssertEqual(sanctuary.perkChoice, SanctuaryPerkChoice(offers: [.fireImmunity, .maxHealth, .goldMagnet], taken: nil))
    }

    func testLegacyDecodeRejectsSpellCountAboveFive() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        let block = validLegacyRawBlock(for: state) { $0.declaredSpellCount = 6 }
        assertDecodeThrows(legacyFlagged(base, block: block)) {
            if case .oversizedCount(.sanctuaryOffers, 6, 5) = $0 { return true }
            return false
        }
    }

    func testLegacyDecodeRejectsUnknownSpellBlueprint() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        let block = validLegacyRawBlock(for: state) { $0.spells = [("no_such_spell", 25)] }
        assertDecodeThrows(legacyFlagged(base, block: block)) {
            if case .invalidBlueprintId("no_such_spell") = $0 { return true }
            return false
        }
    }

    func testLegacyDecodeRejectsSpellIdThatIsNotUTF8() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        // Level, entry tick, seed, spell count and id length precede the first id.
        let firstIdByte = 23

        var block = validLegacyRawBlock(for: state)
        XCTAssertEqual(block[firstIdByte], UInt8(ascii: "f"))
        block[firstIdByte] = 0xFF
        assertInvalidField(legacyFlagged(base, block: block), .sanctuaryOfferPayload)

        var withoutPerkBlock = validLegacyRawBlock(for: state) { $0.perkBlock = [] }
        withoutPerkBlock[firstIdByte] = 0xFF
        assertInvalidField(legacyFlagged(base, block: withoutPerkBlock, flags: SaveCodec.sanctuaryBlockFlag),
                           .sanctuaryOfferPayload)
    }

    func testLegacyDecodeRejectsUnknownWandSlotBlueprint() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        let block = validLegacyRawBlock(for: state) { $0.wandSlotBlueprintId = "no_such_spell" }
        assertDecodeThrows(legacyFlagged(base, block: block)) {
            if case .invalidBlueprintId("no_such_spell") = $0 { return true }
            return false
        }
    }

    func testLegacyDecodeRejectsNegativePrice() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        assertInvalidField(legacyFlagged(base, block: validLegacyRawBlock(for: state) { $0.spells = [("firebolt", -1)] }),
                           .sanctuaryOfferPrice)
        assertInvalidField(legacyFlagged(base, block: validLegacyRawBlock(for: state) { $0.wandPrice = -1 }),
                           .sanctuaryOfferPrice)
    }

    func testLegacyDecodeRejectsDuplicateSpell() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        let block = validLegacyRawBlock(for: state) { $0.spells = [("firebolt", 25), ("firebolt", 30)] }
        assertInvalidField(legacyFlagged(base, block: block), .sanctuaryOfferId)
    }

    func testLegacyDecodeRejectsWandPresentByteTwo() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        var block = validLegacyRawBlock(for: state) { $0.wandPresent = 0 }
        block[block.count - 1 - Self.defaultPerkBlock.count] = 2
        assertInvalidField(legacyFlagged(base, block: block), .sanctuaryOfferPayload)
    }

    func testLegacyBlockRejectsOutOfRangeWandIndex() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        for wandIndex: UInt8 in [6, 255] {
            let withPerkBlock = validLegacyRawBlock(for: state) { $0.wandIndex = wandIndex }
            let withoutPerkBlock = validLegacyRawBlock(for: state) {
                $0.wandIndex = wandIndex
                $0.perkBlock = []
            }
            assertInvalidField(legacyFlagged(base, block: withPerkBlock), .sanctuaryOfferPayload)
            assertInvalidField(legacyFlagged(base, block: withoutPerkBlock, flags: SaveCodec.sanctuaryBlockFlag),
                               .sanctuaryOfferPayload)
        }
        // Every index an old build accepted still loads, as ordinal 0.
        for wandIndex: UInt8 in 0...5 {
            let withPerkBlock = validLegacyRawBlock(for: state) { $0.wandIndex = wandIndex }
            let withoutPerkBlock = validLegacyRawBlock(for: state) {
                $0.wandIndex = wandIndex
                $0.perkBlock = []
            }
            for bytes in [legacyFlagged(base, block: withPerkBlock),
                          legacyFlagged(base, block: withoutPerkBlock, flags: SaveCodec.sanctuaryBlockFlag)] {
                XCTAssertEqual(try codec.decodeRun(bytes).sanctuary?.offers, legacyOffers(), "wand index \(wandIndex)")
            }
        }
    }

    // MARK: - Header refusals, on both layouts

    func testDecodeRejectsSanctuaryLevelMismatch() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        for level in [Int32(state.level), Int32(state.level + 2)] {
            for bytes in bothLayouts(base, for: state, level: level) {
                assertInvalidField(bytes, .sanctuaryLevel)
            }
        }
    }

    func testDecodeRejectsEnteredAtTickAfterTick() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        for bytes in bothLayouts(base, for: state, enteredAtTick: state.tick + 1) {
            assertInvalidField(bytes, .sanctuaryEnteredAtTick)
        }
    }

    func testDecodeRejectsGenerationSeedMismatch() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        for bytes in bothLayouts(base, for: state, generationSeed: state.seed &+ 1) {
            assertInvalidField(bytes, .sanctuaryGenerationSeed)
        }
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
        for bytes in bothLayouts(base, for: state) {
            assertInvalidField(bytes, .sanctuaryModifiers, line: line)
        }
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
        for full in bothLayouts(base, for: state) {
            XCTAssertNoThrow(try codec.decodeRun(full))

            // Every cut inside the block, sealed again with the payload size of
            // the cut, so the block reader (not the size or checksum check) sees it.
            for cut in runContent(base).count..<runContent(full).count {
                let bytes = editingRunContent(full) { $0.removeSubrange(cut...) }
                assertDecodeThrows(bytes) {
                    if case .truncatedInput = $0 { return true }
                    return false
                }
            }
        }
    }

    func testFlaggedDecodeRejectsTrailingBytes() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        for bytes in bothLayouts(base, for: state, trailing: [0]) {
            assertDecodeThrows(bytes) {
                if case .payloadSizeMismatch(bytes.count, bytes.count - 1) = $0 { return true }
                return false
            }
        }
    }

    func testFlagZeroDecodeRejectsTrailingBytes() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        let bytes = editingRunContent(base) { $0.append(0) }
        assertDecodeThrows(bytes) {
            if case .payloadSizeMismatch(bytes.count, bytes.count - 1) = $0 { return true }
            return false
        }
    }

    func testUnknownFlagBitRejected() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        // Bit 3 (creature relations) is independent: with it, an invalid
        // sanctuary combination stays invalid.
        for flags: UInt16 in [0x0002, 0x0004, 0x0005, 0x0006, 0x000A, 0x000C, 0x000E, 0x0010, 0x8000] {
            var bytes = base
            setU16(flags, in: &bytes, at: 6)
            assertDecodeThrows(bytes) {
                if case .unsupportedFlags(flags) = $0 { return true }
                return false
            }
        }
        // 0x0007 is the layout encode writes: with its block it round-trips.
        let current = flagged(base, block: rawOfferBlock(for: state))
        let decoded = try codec.decodeRun(current)
        XCTAssertEqual(decoded.sanctuary, validBlock(for: state))
        XCTAssertEqual(try codec.encodeRun(decoded), current)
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
    private func makeSanctuaryRun(seed: UInt64 = DailyWorld.seed) throws -> CaveRun {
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

    private func shopInventory(of run: CaveRun) throws -> SanctuaryShopInventory {
        guard case .inSanctuary(let visit) = run.sanctuaryState else {
            XCTFail("Expected a sanctuary run")
            throw XCTestError(.failureWhileWaiting)
        }
        return visit.shopInventory
    }

    /// The first seed whose first sanctuary offers `perk`.
    private func seedOffering(_ perk: PerkType) throws -> UInt64 {
        let seed = (0..<500 as Range<UInt64>).lazy.map { DailyWorld.seed &+ $0 }.first {
            SanctuaryPerkChoice.generate(seed: $0, level: 1, activePerks: []).offers.contains(perk)
        }
        return try XCTUnwrap(seed, "none of the 500 seeds from \(DailyWorld.seed) offers \(perk)")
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
        let block = rawOfferBlock(for: state) { $0.perkBlock = perkBlock }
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
        XCTAssertEqual(flags(of: bytes), 0x0007)
        XCTAssertEqual(Array(runContent(bytes).suffix(perkBlockBytes(choice).count)), perkBlockBytes(choice))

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
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, level: 1)
        for _ in 0..<5 { try run.advance(horizontal: 0, jump: false) }
        let level = try saveState(of: run)
        let bytes = try codec.encodeRun(level)
        // The creature-relations block is present when the world spawned a pack.
        let relations = level.creatures.contains(where: \.hasRelationState) ? SaveCodec.creatureRelationsBlockFlag : 0
        XCTAssertEqual(UInt16(bytes[6]) | (UInt16(bytes[7]) << 8), relations,
                       "a level save sets no sanctuary flag")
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
        // A legacy block holds only spells and one wand, so it cannot carry the
        // run's generated shop: the bytes are this run's save with a legacy shop
        // in place of its offer list, and the restored shop is that legacy one
        // (not the unsaved run's, whose digest and bytes therefore differ).
        let run = try makeSanctuaryRun()
        let choice = try perkChoice(of: run)
        let state = try saveState(of: run)
        XCTAssertEqual(state.sanctuary?.level, state.level + 1, "validLegacyRawBlock writes the saved level plus one")
        let base = try codec.encodeRun(withModifiedState(state, clearSanctuary: true))
        let block = validLegacyRawBlock(for: state) { $0.perkBlock = [] }
        let legacy = legacyFlagged(base, block: block, flags: SaveCodec.sanctuaryBlockFlag)

        let decoded = try codec.decodeRun(legacy)
        let sanctuary = try XCTUnwrap(decoded.sanctuary)
        XCTAssertEqual(sanctuary.perkChoice, choice)
        XCTAssertTrue(sanctuary.perkChoice.isOpen)
        XCTAssertEqual(sanctuary.offers, legacyOffers())
        XCTAssertEqual(sanctuary.offers.last?.offerId, "wand:0")

        let restored = try CaveRun.restore(from: decoded)
        let restoredOffers = try shopInventory(of: restored).offers
        XCTAssertEqual(restoredOffers.map(\.id), sanctuary.offers.map(\.offerId))
        XCTAssertEqual(restoredOffers.map(\.price), sanctuary.offers.map(\.price))
        XCTAssertEqual(restoredOffers.map(\.kind), sanctuary.offers.map(\.kind))

        let reencoded = try codec.encodeRun(decoded)
        XCTAssertEqual(flags(of: reencoded), 0x0007, "re-encoding writes flags 0x0007 and the offer list")
        XCTAssertEqual(try codec.decodeRun(reencoded), decoded)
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
        let full = flagged(base, block: rawOfferBlock(for: state) { $0.perkBlock = perkBlock })
        XCTAssertNoThrow(try codec.decodeRun(full))
        let contentEnd = runContent(full).count
        for cut in (contentEnd - perkBlock.count)..<contentEnd {
            let bytes = editingRunContent(full) { $0.removeSubrange(cut...) }
            assertDecodeThrows(bytes) {
                if case .truncatedInput = $0 { return true }
                return false
            }
        }
    }

    func testPerkChoiceFlagWithoutSanctuaryFlagRejected() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        for block in [[UInt8](), validLegacyRawBlock(for: state), rawOfferBlock(for: state)] {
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

    /// Pins the regen baseline: a restored run's wand holds one boost over the
    /// baseline, and reapplying the perks any number of times (as the host does
    /// after a load) never stacks a second boost.
    func testRestoredFasterManaRegenStaysSingleBoostAcrossReapplies() throws {
        let seed = try seedOffering(.fasterManaRegen)
        var run = try makeSanctuaryRun(seed: seed)
        XCTAssertEqual(run.takeSanctuaryPerk(.fasterManaRegen), .taken(.fasterManaRegen))
        let base = run.baseWandManaRegen[0]
        let boosted = FasterManaRegenEffect.boostedRegen(base)
        XCTAssertNotEqual(FasterManaRegenEffect.boostedRegen(boosted), boosted, "a second boost would show")

        var restored = try roundTrip(run)
        XCTAssertEqual(restored.wands[0].manaRegenPerTick, boosted)
        XCTAssertEqual(restored.baseWandManaRegen, run.baseWandManaRegen)

        for _ in 0..<2 {
            restored.reapplyActivePerks()
            XCTAssertEqual(restored.wands[0].manaRegenPerTick, boosted)
            XCTAssertEqual(restored.baseWandManaRegen, run.baseWandManaRegen)
        }

        var next = try XCTUnwrap(restored.exitSanctuary())
        XCTAssertEqual(next.wands[0].manaRegenPerTick, boosted)
        XCTAssertEqual(next.baseWandManaRegen, run.baseWandManaRegen)
        next.reapplyActivePerks()
        XCTAssertEqual(next.wands[0].manaRegenPerTick, boosted)
        XCTAssertEqual(next.baseWandManaRegen, run.baseWandManaRegen)
    }

    func testLevelSaveWandRegenIsPerkFree() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, level: 1)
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
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, level: 1)
        XCTAssertTrue(run.selectPerk(.maxHealth))
        var replaced = run.wands[0]
        replaced.manaRegenPerTick = run.baseWandManaRegen[0] &+ 3
        run.wands[0] = replaced
        XCTAssertNotEqual(run.wands[0].manaRegenPerTick, run.baseWandManaRegen[0], "precondition")

        let state = try saveState(of: run)
        XCTAssertEqual(state.wands[0].manaRegenPerTick, replaced.manaRegenPerTick)
        XCTAssertEqual(run.wandsWithoutPerkRegen(), run.wands)
    }

    // MARK: - Shop reroll (header flag bit 4)

    private var standardSpellIds: [String] { RecipeRegistry.standard.recipes.map { $0.id } }

    /// A sanctuary run that bought `wand:0` and then rerolled its shop, so the
    /// shop holds a new `wand:0`.
    private func makeRerolledRun() throws -> CaveRun {
        var run = try makeSanctuaryRun()
        run.testSetRunGold(1_000)
        guard case .success = run.purchaseSanctuaryOffer("wand:0") else {
            XCTFail("wand:0 should be for sale")
            throw XCTestError(.failureWhileWaiting)
        }
        XCTAssertEqual(run.rerollSanctuaryShop(unlockedSpellIds: standardSpellIds), .rerolled)
        return run
    }

    private func visit(of run: CaveRun) throws -> SanctuaryVisit {
        guard case .inSanctuary(let visit) = run.sanctuaryState else {
            XCTFail("Expected a sanctuary run")
            throw XCTestError(.failureWhileWaiting)
        }
        return visit
    }

    /// The base state with one provoked creature, so the creature-relations
    /// block is written; `unrelated` is the same state with that creature
    /// unprovoked, so the two encodings differ by exactly that block. The
    /// world's own creatures carry no relation state in either.
    private func makeRelatedStates() throws -> (related: RunSaveState, unrelated: RunSaveState) {
        var run = try CaveRun(seed: DailyWorld.seed, width: 512, height: 256, level: 1)
        for tick in 0..<120 {
            try run.advance(horizontal: (tick / 20) % 2 == 0 ? 1 : -1, jump: tick % 30 == 0)
        }
        let origin = run.character.position
        _ = try XCTUnwrap(run.addCreature(kind: .crawler, at: CellPosition(x: origin.x + 8, y: origin.y)))
        for index in run.creatures.indices {
            run.testMutateCreature(at: index) {
                $0.packId = nil
                $0.provoked = false
                $0.lockedTargetId = nil
            }
        }
        let index = try XCTUnwrap(run.creatures.indices.last)
        let unrelated = try saveState(of: run)
        run.testMutateCreature(at: index) { $0.provoked = true }
        let related = try saveState(of: run)
        XCTAssertTrue(related.creatures.contains(where: \.hasRelationState), "precondition")
        XCTAssertFalse(unrelated.creatures.contains(where: \.hasRelationState), "precondition")
        return (related, unrelated)
    }

    func testRerollUsedRoundTripKeepsIndexAndOffers() throws {
        let run = try makeRerolledRun()
        let usedVisit = try visit(of: run)
        XCTAssertEqual(usedVisit.rerollIndex, 1)
        XCTAssertEqual(usedVisit.shopInventory.offers.filter { $0.kind == .wand }.map(\.id), ["wand:0", "wand:1"],
                       "the reused wand:0 id is a new offer")

        let bytes = try codec.encodeRun(saveState(of: run))
        XCTAssertEqual(flags(of: bytes), 0x0017)
        XCTAssertEqual(runContent(bytes).last, 1, "the reroll index byte ends the block")
        let decoded = try codec.decodeRun(bytes)
        XCTAssertEqual(decoded.sanctuary?.rerollIndex, 1)
        XCTAssertEqual(try codec.encodeRun(decoded), bytes)

        let restored = try CaveRun.restore(from: decoded)
        let restoredVisit = try visit(of: restored)
        XCTAssertEqual(restoredVisit, usedVisit)
        XCTAssertTrue(restoredVisit.isRerollUsed)
        XCTAssertEqual(restoredVisit.shopInventory.offers, usedVisit.shopInventory.offers)
        XCTAssertEqual(restored.runGold, run.runGold)
    }

    func testUnusedRerollSaveIsByteIdenticalToBaseline() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        let baseline = flagged(base, block: rawOfferBlock(for: state))

        let bytes = try codec.encodeRun(withModifiedState(state, sanctuary: validBlock(for: state)))
        XCTAssertEqual(flags(of: bytes), 0x0007)
        XCTAssertEqual(bytes, baseline, "an unused reroll writes no flag and no byte")
        XCTAssertEqual(try codec.decodeRun(bytes).sanctuary?.rerollIndex, 0)

        let run = try makeSanctuaryRun()
        XCTAssertEqual(flags(of: try codec.encodeRun(saveState(of: run))), 0x0007)
    }

    func testMissingRerollFlagLoadsAsUnused() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        for bytes in bothLayouts(base, for: state) {
            XCTAssertNotEqual(flags(of: bytes) & SaveCodec.sanctuaryRerollFlag, SaveCodec.sanctuaryRerollFlag)
            XCTAssertEqual(try codec.decodeRun(bytes).sanctuary?.rerollIndex, 0)
        }
    }

    func testRerollFlagAcceptedOnlyWithAllSanctuaryBits() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)

        // Bit 4 with the full sanctuary bits and its byte: accepted.
        let used = flagged(base, block: rawOfferBlock(for: state) + [1], flags: 0x0017)
        let decoded = try codec.decodeRun(used)
        XCTAssertEqual(decoded.sanctuary?.rerollIndex, 1)
        XCTAssertEqual(try codec.encodeRun(decoded), used)

        // With the creature-relations bit as well (0x001F): accepted.
        let (related, _) = try makeRelatedStates()
        let withRelations = try codec.encodeRun(withModifiedState(
            related, sanctuary: SanctuarySaveState(
                level: related.level + 1, enteredAtTick: related.tick, generationSeed: related.seed,
                offers: oneOfferOfEachKind(),
                perkChoice: SanctuaryPerkChoice(offers: [.fireImmunity, .maxHealth, .goldMagnet], taken: nil),
                rerollIndex: 1)))
        XCTAssertEqual(flags(of: withRelations), 0x001F)
        XCTAssertEqual(try codec.decodeRun(withRelations).sanctuary?.rerollIndex, 1)

        // Bit 4 without bits 0, 1 and 2 together: refused before the payload is read.
        for flags: UInt16 in [0x0010, 0x0011, 0x0013, 0x0015, 0x0018, 0x0019, 0x001B] {
            var bytes = base
            setU16(flags, in: &bytes, at: 6)
            assertDecodeThrows(bytes) {
                if case .unsupportedFlags(flags) = $0 { return true }
                return false
            }
        }
    }

    func testRerollIndexAboveOneIsRefused() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        for index: UInt8 in [2, 3, 255] {
            assertInvalidField(flagged(base, block: rawOfferBlock(for: state) + [index], flags: 0x0017),
                               .sanctuaryRerollIndex)
        }
        // The encoder refuses the same values, and a negative one.
        for index in [2, 255, -1] {
            let block = SanctuarySaveState(
                level: state.level + 1, enteredAtTick: state.tick, generationSeed: state.seed,
                offers: oneOfferOfEachKind(),
                perkChoice: SanctuaryPerkChoice(offers: [.fireImmunity, .maxHealth, .goldMagnet], taken: nil),
                rerollIndex: index)
            XCTAssertThrowsError(try codec.encodeRun(withModifiedState(state, sanctuary: block))) {
                XCTAssertEqual($0 as? SaveError, .invalidGameplayField(.sanctuaryRerollIndex), "index \(index)")
            }
        }
    }

    func testFlaggedRerollIndexZeroIsRefused() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        assertInvalidField(flagged(base, block: rawOfferBlock(for: state) + [0], flags: 0x0017),
                           .sanctuaryRerollIndex)
    }

    func testTruncatedRerollByteIsRefused() throws {
        let state = try makeBaseState()
        let base = try codec.encodeRun(state)
        let missing = flagged(base, block: rawOfferBlock(for: state), flags: 0x0017)
        assertDecodeThrows(missing) {
            if case .truncatedInput = $0 { return true }
            return false
        }
        XCTAssertNoThrow(try codec.decodeRun(flagged(base, block: rawOfferBlock(for: state) + [1], flags: 0x0017)))
    }

    func testRerollFlagWithCreatureRelationsRoundTrips() throws {
        let (related, unrelated) = try makeRelatedStates()
        func block(rerollIndex: Int) -> SanctuarySaveState {
            SanctuarySaveState(
                level: related.level + 1, enteredAtTick: related.tick, generationSeed: related.seed,
                offers: oneOfferOfEachKind(),
                perkChoice: SanctuaryPerkChoice(offers: [.fireImmunity, .maxHealth, .goldMagnet], taken: nil),
                rerollIndex: rerollIndex)
        }
        let unusedBytes = try codec.encodeRun(withModifiedState(related, sanctuary: block(rerollIndex: 0)))
        let usedBytes = try codec.encodeRun(withModifiedState(related, sanctuary: block(rerollIndex: 1)))
        XCTAssertEqual(flags(of: unusedBytes), 0x000F)
        XCTAssertEqual(flags(of: usedBytes), 0x001F)

        // The byte sits right after the perk block, before the relations block.
        let relationsLength = try codec.encodeRun(related).count - codec.encodeRun(unrelated).count
        let byteOffset = runContent(usedBytes).count - relationsLength - 1
        XCTAssertEqual(usedBytes[byteOffset], 1)
        let withoutByte = editingRunContent(usedBytes) { bytes in
            bytes.remove(at: byteOffset)
            setU16(0x000F, in: &bytes, at: 6)
        }
        XCTAssertEqual(withoutByte, unusedBytes)

        let decoded = try codec.decodeRun(usedBytes)
        XCTAssertEqual(decoded.sanctuary, block(rerollIndex: 1))
        XCTAssertEqual(decoded.creatures.filter(\.provoked).count, related.creatures.filter(\.provoked).count)
        XCTAssertEqual(try codec.encodeRun(decoded), usedBytes)
    }

    func testLoadedUsedRunRefusesSecondReroll() throws {
        var restored = try roundTrip(makeRerolledRun())
        let before = try visit(of: restored)
        let goldBefore = restored.runGold
        XCTAssertGreaterThanOrEqual(goldBefore, SanctuaryVisit.rerollPrice)

        XCTAssertEqual(restored.rerollSanctuaryShop(unlockedSpellIds: standardSpellIds), .alreadyUsed)
        XCTAssertEqual(restored.runGold, goldBefore)
        XCTAssertEqual(try visit(of: restored), before)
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
            let inventory = SanctuaryShopGenerator.generate(seed: seed, level: Int(seed % 7), unlockedSpellIds: ids,
                                                            activePerks: [], freeChoicePerks: [])
            let spells = inventory.offers.filter { $0.kind == .spell }
            XCTAssertTrue(SanctuaryShopGenerator.maximumCount(of: .spell) >= spells.count)
            for offer in spells {
                XCTAssertTrue(offer.id.hasPrefix("spell:"))
                let blueprintId = String(offer.id.dropFirst("spell:".count))
                XCTAssertNotNil(RecipeRegistry.blueprintById[blueprintId], offer.id)
                guard case .spell(let spell) = offer.item else { return XCTFail(offer.id) }
                XCTAssertEqual(spell.blueprint.id, blueprintId)
            }
            XCTAssertEqual(inventory.offers.filter { $0.kind == .wand }.map(\.id),
                           (0..<SanctuaryShopGenerator.wandCount).map(SanctuaryShopOffer.wandId(ordinal:)))
        }
    }
}

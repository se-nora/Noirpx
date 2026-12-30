import WorldTestSupport
import XCTest
@testable import SimulationCore

/// The mixed sanctuary shop: what `SanctuaryShopGenerator` draws for every
/// kind, and what buying each kind does to the run.
final class SanctuaryShopTests: XCTestCase {
    /// The unlock list the host passes on every sanctuary entry.
    private let standardIds = RecipeRegistry.standard.recipes.map { $0.id }

    /// Perks the shop can sell: every perk but `craftAnywhere`.
    private let offerablePerks = PerkType.allCases.filter { $0 != .craftAnywhere }

    // MARK: - Helpers

    /// The free choice a visit at `seed` and `level` opens with.
    private func freeChoice(seed: UInt64, level: Int, activePerks: Set<PerkType>) -> [PerkType] {
        SanctuaryPerkChoice.generate(seed: seed, level: level, activePerks: activePerks).offers
    }

    /// The shop a visit at `seed` and `level` generates, beside its free choice.
    private func generate(
        seed: UInt64,
        level: Int,
        unlockedSpellIds: [String]? = nil,
        activePerks: Set<PerkType> = []
    ) -> SanctuaryShopInventory {
        SanctuaryShopGenerator.generate(
            seed: seed, level: level, unlockedSpellIds: unlockedSpellIds ?? standardIds,
            activePerks: activePerks,
            freeChoicePerks: freeChoice(seed: seed, level: level, activePerks: activePerks))
    }

    private func offers(of kind: SanctuaryShopItem.Kind, in inventory: SanctuaryShopInventory) -> [SanctuaryShopOffer] {
        inventory.offers.filter { $0.kind == kind }
    }

    private func perks(in inventory: SanctuaryShopInventory) -> [PerkType] {
        inventory.offers.compactMap { offer in
            guard case .perk(let perk) = offer.item else { return nil }
            return perk
        }
    }

    /// `id=price` per offer, in shop order.
    private func pricedIds(_ offers: [SanctuaryShopOffer]) -> [String] {
        offers.map { "\($0.id)=\($0.price)" }
    }

    private func enterSanctuary(seed: UInt64 = DailyWorld.seed, level: Int = 1) throws -> CaveRun {
        var run = try CaveRun(seed: seed, width: 256, height: 128, level: level)
        run.levelComplete = true
        return try XCTUnwrap(run.nextLevel(unlockedSpellIds: standardIds))
    }

    private func visit(of run: CaveRun) throws -> SanctuaryVisit {
        guard case .inSanctuary(let visit) = run.sanctuaryState else {
            XCTFail("Expected a sanctuary run")
            throw XCTestError(.failureWhileWaiting)
        }
        return visit
    }

    private func shop(of run: CaveRun) throws -> SanctuaryShopInventory {
        try visit(of: run).shopInventory
    }

    private func firstOffer(of kind: SanctuaryShopItem.Kind, in run: CaveRun) throws -> SanctuaryShopOffer {
        try XCTUnwrap(offers(of: kind, in: try shop(of: run)).first, "no \(kind) offer")
    }

    /// Buys `offer` with `gold` in hand and checks what every purchase does:
    /// the price is paid and only that offer leaves the shop, the rest in order.
    private func buy(_ offer: SanctuaryShopOffer, in run: inout CaveRun, gold: Int = 1_000) throws {
        run.testSetRunGold(gold)
        let before = try shop(of: run)
        XCTAssertEqual(run.purchaseSanctuaryOffer(offer.id), .success(offer: offer), offer.id)
        XCTAssertEqual(run.runGold, gold - offer.price, offer.id)
        XCTAssertEqual(try shop(of: run).offers, before.offers.filter { $0.id != offer.id }, offer.id)
    }

    // MARK: - Generation

    func testShopShapeOverHundredSeedsAndFiveLevels() {
        for seed in 1 ... 100 as ClosedRange<UInt64> {
            for level in 1 ... 5 {
                let context = "seed \(seed) level \(level)"
                let active: Set<PerkType> = [offerablePerks[Int(seed) % offerablePerks.count]]
                let choice = freeChoice(seed: seed, level: level, activePerks: active)
                let inventory = SanctuaryShopGenerator.generate(
                    seed: seed, level: level, unlockedSpellIds: standardIds,
                    activePerks: active, freeChoicePerks: choice)

                XCTAssertEqual(inventory.generationSeed, seed, context)
                XCTAssertTrue(SanctuaryShopGenerator.spellCountRange.contains(offers(of: .spell, in: inventory).count), context)
                XCTAssertEqual(offers(of: .wand, in: inventory).count, 3, context)
                XCTAssertEqual(offers(of: .flaskFill, in: inventory).count, 2, context)
                XCTAssertEqual(offers(of: .perk, in: inventory).count, 3, context)
                XCTAssertLessThanOrEqual(inventory.offers.count, SanctuaryShopInventory.maximumOffers, context)

                let kinds = inventory.offers.map(\.kind)
                XCTAssertEqual(kinds, kinds.sorted(), "offers grouped in kind order, \(context)")
                let ids = inventory.offers.map(\.id)
                XCTAssertEqual(Set(ids).count, ids.count, "no duplicate id, \(context)")
                XCTAssertEqual(offers(of: .wand, in: inventory).map(\.id), (0 ..< 3).map { SanctuaryShopOffer.wandId(ordinal: $0) }, context)
                XCTAssertEqual(offers(of: .flaskFill, in: inventory).map(\.id), (0 ..< 2).map { SanctuaryShopOffer.flaskFillId(ordinal: $0) }, context)

                var fillMaterials: [Material] = []
                for offer in inventory.offers {
                    let offerContext = "\(offer.id), \(context)"
                    switch offer.item {
                    case .spell(let spell):
                        XCTAssertTrue(SanctuaryShopGenerator.spellPriceRange.contains(offer.price), offerContext)
                        XCTAssertEqual(offer.id, SanctuaryShopOffer.spellId(blueprintId: spell.blueprint.id), offerContext)
                        XCTAssertTrue(standardIds.contains(spell.blueprint.id), offerContext)
                    case .wand:
                        XCTAssertTrue(SanctuaryShopGenerator.wandPriceRange.contains(offer.price), offerContext)
                    case .flaskFill(let fill):
                        XCTAssertTrue(SanctuaryShopGenerator.flaskFillPriceRange.contains(offer.price), offerContext)
                        XCTAssertTrue(Flask.isCollectible(fill.material), offerContext)
                        XCTAssertTrue(SanctuaryShopGenerator.flaskFillCellRange.contains(fill.cells), offerContext)
                        fillMaterials.append(fill.material)
                    case .perk(let perk):
                        XCTAssertTrue(SanctuaryShopGenerator.perkPriceRange.contains(offer.price), offerContext)
                        XCTAssertEqual(offer.id, SanctuaryShopOffer.perkId(perk), offerContext)
                        XCTAssertNotEqual(perk, .craftAnywhere, offerContext)
                        XCTAssertFalse(active.contains(perk), "an active perk is never sold, \(offerContext)")
                        XCTAssertFalse(choice.contains(perk), "a free-choice perk is never sold, \(offerContext)")
                    }
                }
                XCTAssertEqual(Set(fillMaterials).count, fillMaterials.count, "two different liquids, \(context)")
            }
        }
    }

    func testSameInputsGiveEqualShop() {
        for level in 1 ... 5 {
            XCTAssertEqual(generate(seed: 42, level: level), generate(seed: 42, level: level), "level \(level)")
            XCTAssertEqual(generate(seed: 7, level: level, activePerks: [.goldMagnet]),
                           generate(seed: 7, level: level, activePerks: [.goldMagnet]), "level \(level)")
        }
        XCTAssertNotEqual(generate(seed: 42, level: 1).offers, generate(seed: 43, level: 1).offers)
        XCTAssertNotEqual(generate(seed: 42, level: 1).offers, generate(seed: 42, level: 2).offers)
    }

    func testExhaustedPerkPoolGivesFewerPerksWithoutPadding() {
        let free = Array(offerablePerks.prefix(3))
        let unrestricted = SanctuaryShopGenerator.generate(
            seed: 42, level: 1, unlockedSpellIds: standardIds, activePerks: [], freeChoicePerks: free)
        for left in 0 ..< SanctuaryShopGenerator.perkCount {
            let remaining = Array(offerablePerks.dropFirst(free.count).prefix(left))
            let active = Set(offerablePerks.dropFirst(free.count + left))
            let inventory = SanctuaryShopGenerator.generate(
                seed: 42, level: 1, unlockedSpellIds: standardIds, activePerks: active, freeChoicePerks: free)
            XCTAssertEqual(perks(in: inventory).count, left, "\(left) perks left in the pool")
            XCTAssertEqual(Set(perks(in: inventory)), Set(remaining))
            XCTAssertEqual(inventory.offers.filter { $0.kind != .perk }, unrestricted.offers.filter { $0.kind != .perk },
                           "the other kinds are generated as before with \(left) perks left")
        }

        let everyPerkHeld = SanctuaryShopGenerator.generate(
            seed: 42, level: 1, unlockedSpellIds: standardIds, activePerks: Set(PerkType.allCases), freeChoicePerks: [])
        XCTAssertTrue(perks(in: everyPerkHeld).isEmpty)
        XCTAssertEqual(offers(of: .wand, in: everyPerkHeld).count, 3)
        XCTAssertEqual(offers(of: .flaskFill, in: everyPerkHeld).count, 2)
        XCTAssertTrue(SanctuaryShopGenerator.spellCountRange.contains(offers(of: .spell, in: everyPerkHeld).count))
    }

    func testEmptyUnlockListGivesNoSpellsAndTheSameOtherOffers() {
        for level in 1 ... 5 {
            let full = generate(seed: 42, level: level)
            let empty = generate(seed: 42, level: level, unlockedSpellIds: [])
            XCTAssertTrue(offers(of: .spell, in: empty).isEmpty, "level \(level)")
            XCTAssertEqual(empty.offers, full.offers.filter { $0.kind != .spell },
                           "wands, flask fills and perks never depend on the spell pool, level \(level)")
        }
    }

    func testShortUnlockListSellsEverySpellWithoutPadding() {
        let pool = Array(standardIds.prefix(2))
        XCTAssertLessThan(pool.count, SanctuaryShopGenerator.spellCountRange.lowerBound)
        for level in 1 ... 5 {
            let inventory = generate(seed: 42, level: level, unlockedSpellIds: pool)
            XCTAssertEqual(Set(offers(of: .spell, in: inventory).map(\.id)),
                           Set(pool.map { SanctuaryShopOffer.spellId(blueprintId: $0) }), "level \(level)")
        }
    }

    func testUnknownBlueprintOfferSkippedWithoutShiftingLaterPrices() throws {
        let prefix = SanctuaryShopOffer.spellId(blueprintId: "")
        for level in 1 ... 5 {
            let known = generate(seed: 42, level: level)
            let first = try XCTUnwrap(offers(of: .spell, in: known).first, "level \(level)")
            let blueprintId = String(first.id.dropFirst(prefix.count))
            XCTAssertEqual(SanctuaryShopOffer.spellId(blueprintId: blueprintId), first.id)

            var ids = standardIds
            let position = try XCTUnwrap(ids.firstIndex(of: blueprintId), "level \(level)")
            ids[position] = "no_such_spell"
            let result = generate(seed: 42, level: level, unlockedSpellIds: ids)

            let expected = known.offers.filter { $0.id != first.id }
            XCTAssertEqual(pricedIds(result.offers), pricedIds(expected),
                           "every other offer keeps its id and price, level \(level)")
            XCTAssertEqual(result.offers, expected, "level \(level)")
        }
    }

    /// The headless route `sanctuary-shop-bought` clicks `buySanctuaryOffer:<i>`
    /// for the last perk, the last flask fill, the last wand and spell 0,
    /// highest index first, in the seed-42 level-1 shop the host generates.
    func testSeed42Level1ShopKindsUsedByTheBoughtRoute() throws {
        let run = try enterSanctuary(seed: 42, level: 1)
        let visit = try visit(of: run)
        let generated = SanctuaryShopGenerator.generate(
            seed: 42, level: visit.level - 1, unlockedSpellIds: standardIds,
            activePerks: [], freeChoicePerks: visit.perkChoice.offers)
        XCTAssertEqual(visit.shopInventory, generated)

        let kinds = generated.offers.map(\.kind)
        XCTAssertEqual(kinds, [.spell, .spell, .spell, .wand, .wand, .wand, .flaskFill, .flaskFill, .perk, .perk, .perk],
                       "seed 42 level 1 sells 3 spells")
        XCTAssertEqual(kinds.firstIndex(of: .spell), 0)
        XCTAssertEqual(kinds.lastIndex(of: .wand), 5)
        XCTAssertEqual(kinds.lastIndex(of: .flaskFill), 7)
        XCTAssertEqual(kinds.lastIndex(of: .perk), 10)
    }

    // MARK: - Purchase

    func testBuyingASpellPutsItInTheFirstWandsNextSlot() throws {
        var run = try enterSanctuary()
        let offer = try firstOffer(of: .spell, in: run)
        guard case .spell(let spell) = offer.item else { return XCTFail(offer.id) }
        let wandsBefore = run.wands
        let slot = run.wands[0].slotIndexForNewSpell
        try buy(offer, in: &run)
        XCTAssertEqual(run.wands[0].slots[slot], spell)
        var expected = wandsBefore
        expected[0].slots[slot] = spell
        XCTAssertEqual(run.wands, expected, "only that slot changes")
    }

    func testBuyingAWandReplacesTheFirstWand() throws {
        var run = try enterSanctuary()
        let offer = try firstOffer(of: .wand, in: run)
        guard case .wand(let wand) = offer.item else { return XCTFail(offer.id) }
        let otherWands = Array(run.wands.dropFirst())
        try buy(offer, in: &run)
        XCTAssertEqual(run.wands[0], wand)
        XCTAssertEqual(Array(run.wands.dropFirst()), otherWands)
    }

    func testBuyingAFlaskFillFillsTheFlask() throws {
        var run = try enterSanctuary()
        let offer = try firstOffer(of: .flaskFill, in: run)
        guard case .flaskFill(let fill) = offer.item else { return XCTFail(offer.id) }
        let capacity = run.flask.capacity
        try buy(offer, in: &run)
        XCTAssertEqual(run.flask.contents, [fill.material: min(fill.cells, capacity)])
        XCTAssertEqual(run.flask.capacity, capacity)
    }

    func testBuyingAPerkActivatesIt() throws {
        var run = try enterSanctuary()
        let offer = try firstOffer(of: .perk, in: run)
        guard case .perk(let perk) = offer.item else { return XCTFail(offer.id) }
        XCTAssertFalse(run.activePerks.contains(perk))
        try buy(offer, in: &run)
        XCTAssertTrue(run.activePerks.contains(perk))
    }

    func testInsufficientGoldLeavesGoldAndOffersUnchanged() throws {
        let entered = try enterSanctuary()
        for kind in SanctuaryShopItem.Kind.allCases {
            var run = entered
            let offer = try firstOffer(of: kind, in: run)
            run.testSetRunGold(offer.price - 1)
            let shopBefore = try shop(of: run)
            XCTAssertEqual(run.purchaseSanctuaryOffer(offer.id), .insufficientGold, offer.id)
            XCTAssertEqual(run.runGold, offer.price - 1, offer.id)
            XCTAssertEqual(try shop(of: run), shopBefore, offer.id)
            XCTAssertEqual(run.wands, entered.wands, offer.id)
            XCTAssertEqual(run.flask, entered.flask, offer.id)
            XCTAssertEqual(run.activePerks, entered.activePerks, offer.id)
        }
    }

    func testUnknownOfferIdIsInvalid() throws {
        var run = try enterSanctuary()
        run.testSetRunGold(1_000)
        let shopBefore = try shop(of: run)
        let unknownIds = ["", "no_such_offer", SanctuaryShopOffer.spellId(blueprintId: "no_such_spell"),
                          SanctuaryShopOffer.wandId(ordinal: 3), SanctuaryShopOffer.flaskFillId(ordinal: 2),
                          SanctuaryShopOffer.perkId(.craftAnywhere)]
        for id in unknownIds {
            XCTAssertEqual(run.purchaseSanctuaryOffer(id), .invalidOffer, id)
            XCTAssertEqual(run.runGold, 1_000, id)
            XCTAssertEqual(try shop(of: run), shopBefore, id)
        }
    }

    func testPurchaseOutsideSanctuaryIsInvalid() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, level: 1)
        run.testSetRunGold(1_000)
        XCTAssertEqual(run.purchaseSanctuaryOffer(SanctuaryShopOffer.wandId(ordinal: 0)), .invalidOffer)
        XCTAssertEqual(run.runGold, 1_000)
        XCTAssertEqual(run.sanctuaryState, .notInSanctuary)
    }

    func testPerkAlreadyActiveIsInvalid() throws {
        var run = try enterSanctuary()
        let offer = try firstOffer(of: .perk, in: run)
        guard case .perk(let perk) = offer.item else { return XCTFail(offer.id) }
        XCTAssertTrue(run.selectPerk(perk))
        run.testSetRunGold(1_000)
        let shopBefore = try shop(of: run)
        let perksBefore = run.activePerks
        XCTAssertEqual(run.purchaseSanctuaryOffer(offer.id), .invalidOffer)
        XCTAssertEqual(run.runGold, 1_000)
        XCTAssertEqual(try shop(of: run), shopBefore)
        XCTAssertEqual(run.activePerks, perksBefore)
    }

    func testSpellIntoFullWandUsesSlotIndexForNewSpell() throws {
        var run = try enterSanctuary()
        let offer = try firstOffer(of: .spell, in: run)
        guard case .spell(let bought) = offer.item else { return XCTFail(offer.id) }
        let fillerId = try XCTUnwrap(standardIds.first { $0 != bought.blueprint.id })
        let filler = Spell(blueprint: try XCTUnwrap(RecipeRegistry.blueprintById[fillerId]))
        run.wands[0].slots = Array(repeating: filler, count: run.wands[0].slots.count)
        let lastSlot = run.wands[0].slots.count - 1
        run.wands[0].setActiveSlot(lastSlot)
        XCTAssertEqual(run.wands[0].slotIndexForNewSpell, lastSlot, "a full wand takes the spell in its selected slot")

        try buy(offer, in: &run)
        XCTAssertEqual(run.wands[0].slots[lastSlot], bought)
        XCTAssertEqual(Array(run.wands[0].slots.dropLast()), Array(repeating: filler, count: lastSlot))
    }

    func testFlaskFillReplacesContentsCappedAtCapacity() throws {
        var run = try enterSanctuary()
        let fills = try offers(of: .flaskFill, in: shop(of: run)).compactMap { offer -> (offer: SanctuaryShopOffer, fill: FlaskFill)? in
            guard case .flaskFill(let fill) = offer.item else { return nil }
            return (offer, fill)
        }
        let largest = try XCTUnwrap(fills.max { $0.fill.cells < $1.fill.cells })
        XCTAssertGreaterThan(largest.fill.cells, 1, "seed \(DailyWorld.seed) needs a fill larger than one cell")
        let capacity = largest.fill.cells - 1
        let other: Material = largest.fill.material == .oil ? .water : .oil
        run.flask = Flask(capacity: capacity)
        XCTAssertEqual(run.flask.collect(material: other, cells: capacity), capacity)

        try buy(largest.offer, in: &run)
        XCTAssertEqual(run.flask.contents, [largest.fill.material: capacity],
                       "the old contents are gone and the fill stops at the capacity")
        XCTAssertEqual(run.flask.capacity, capacity)
    }

    func testBoughtPerkNotOfferedByALaterSanctuarysShopOrFreeChoice() throws {
        var run = try enterSanctuary()
        let perkOffers = try offers(of: .perk, in: shop(of: run))
        XCTAssertFalse(perkOffers.isEmpty)
        var bought: Set<PerkType> = []
        for offer in perkOffers {
            guard case .perk(let perk) = offer.item else { return XCTFail(offer.id) }
            try buy(offer, in: &run)
            bought.insert(perk)
        }
        XCTAssertTrue(bought.isSubset(of: run.activePerks))

        var next = try XCTUnwrap(run.exitSanctuary())
        XCTAssertTrue(bought.isSubset(of: next.activePerks))
        next.levelComplete = true
        let second = try XCTUnwrap(next.nextLevel(unlockedSpellIds: standardIds))
        let secondVisit = try visit(of: second)
        XCTAssertTrue(bought.isDisjoint(with: perks(in: secondVisit.shopInventory)),
                      "a bought perk is never sold again")
        XCTAssertTrue(bought.isDisjoint(with: secondVisit.perkChoice.offers),
                      "a bought perk is never offered free")
        XCTAssertEqual(secondVisit.shopInventory, SanctuaryShopGenerator.generate(
            seed: next.seed, level: next.level, unlockedSpellIds: standardIds,
            activePerks: next.activePerks, freeChoicePerks: secondVisit.perkChoice.offers))
    }
}

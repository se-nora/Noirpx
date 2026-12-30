import WorldTestSupport
import XCTest
@testable import SimulationCore

/// The one paid reroll of a sanctuary visit: the generator's index 1 lists, the
/// per-kind prefix rule, and what `CaveRun.rerollSanctuaryShop` does and refuses.
final class SanctuaryShopRerollTests: XCTestCase {
    /// The unlock list the host passes on every sanctuary entry.
    private let standardIds = RecipeRegistry.standard.recipes.map { $0.id }

    // MARK: - Digest helpers

    /// FNV-1a 64 over `text`, stable across runs.
    private static func fnv1a64(_ text: String) -> UInt64 {
        text.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x0000_0100_0000_01b3 }
    }

    /// One canonical line per offer: id, kind, price and every payload field.
    private static func canonicalLine(_ offer: SanctuaryShopOffer) -> String {
        let payload: String
        switch offer.item {
        case .spell(let spell):
            payload = "\(spell.blueprint.id),\(spell.cooldownRemaining),\(spell.modifierApplied)"
        case .wand(let wand):
            let slotIds = wand.slots.map { $0?.blueprint.id ?? "-" }.joined(separator: ",")
            payload = "\(wand.capacity),\(wand.activeSlotIndex),\(wand.castDelayTicks),\(wand.rechargeTimeTicks),"
                + "\(wand.manaMax),\(wand.manaRegenPerTick),\(wand.spreadDegrees),[\(slotIds)]"
        case .flaskFill(let fill):
            payload = "\(fill.material.rawValue),\(fill.cells)"
        case .perk(let perk):
            payload = perk.description
        }
        return "\(offer.id)|\(offer.kind.rawValue)|\(offer.price)|\(payload)"
    }

    /// The digest of every inventory for seeds 1...100 and levels 1...5.
    private func indexZeroDigest(activePerks: Set<PerkType>) -> UInt64 {
        var lines: [String] = []
        for seed in UInt64(1) ... 100 {
            for level in 1 ... 5 {
                let freeChoice = SanctuaryPerkChoice.generate(seed: seed, level: level, activePerks: activePerks).offers
                let inventory = SanctuaryShopGenerator.generate(
                    seed: seed, level: level, unlockedSpellIds: standardIds,
                    activePerks: activePerks, freeChoicePerks: freeChoice)
                lines.append("seed=\(seed) level=\(level)")
                lines += inventory.offers.map(Self.canonicalLine)
            }
        }
        return Self.fnv1a64(lines.joined(separator: "\n"))
    }

    // MARK: - Index 0 pins

    func testIndexZeroFullInventoryDigestIsPinned() {
        XCTAssertEqual(indexZeroDigest(activePerks: []), 0x7a07_ddc5_9d5e_310a)
    }

    func testIndexZeroDigestWithHeldAndFreeChoicePerksIsPinned() {
        XCTAssertEqual(indexZeroDigest(activePerks: [.maxHealth, .goldMagnet]), 0xac0f_6adc_b454_4fe0)
    }

    // MARK: - Helpers

    /// What a refused call must leave as it was.
    private struct RunState: Equatable {
        let sanctuaryState: SanctuaryState
        let runGold: Int
        let activePerks: Set<PerkType>
        let wand: Wand
        let flaskContents: [Material: Int]

        init(_ run: CaveRun) {
            sanctuaryState = run.sanctuaryState
            runGold = run.runGold
            activePerks = run.activePerks
            wand = run.wands[0]
            flaskContents = run.flask.contents
        }
    }

    private func enterSanctuary(seed: UInt64 = DailyWorld.seed, level: Int = 1, gold: Int = 1_000) throws -> CaveRun {
        var run = try CaveRun(seed: seed, width: 256, height: 128, level: level)
        run.levelComplete = true
        var sanctuaryRun = try XCTUnwrap(run.nextLevel(unlockedSpellIds: standardIds))
        sanctuaryRun.testSetRunGold(gold)
        return sanctuaryRun
    }

    private func visit(of run: CaveRun) throws -> SanctuaryVisit {
        guard case .inSanctuary(let visit) = run.sanctuaryState else {
            XCTFail("Expected a sanctuary run")
            throw XCTestError(.failureWhileWaiting)
        }
        return visit
    }

    private func offers(of kind: SanctuaryShopItem.Kind, in inventory: SanctuaryShopInventory) -> [SanctuaryShopOffer] {
        inventory.offers.filter { $0.kind == kind }
    }

    private func priceRange(of kind: SanctuaryShopItem.Kind) -> ClosedRange<Int> {
        switch kind {
        case .spell: return SanctuaryShopGenerator.spellPriceRange
        case .wand: return SanctuaryShopGenerator.wandPriceRange
        case .flaskFill: return SanctuaryShopGenerator.flaskFillPriceRange
        case .perk: return SanctuaryShopGenerator.perkPriceRange
        }
    }

    /// The reroll candidates the run at `level` draws at `rerollIndex`.
    private func candidates(of run: CaveRun, seed: UInt64 = DailyWorld.seed, level: Int = 1, rerollIndex: Int = 1) throws
        -> SanctuaryShopInventory {
        SanctuaryShopGenerator.generate(
            seed: seed, level: level, rerollIndex: rerollIndex, unlockedSpellIds: standardIds,
            activePerks: run.activePerks, freeChoicePerks: try visit(of: run).perkChoice.offers)
    }

    // MARK: - Generator

    func testIndexZeroEqualsDefaultGenerateOverHundredSeedsAndFiveLevels() {
        for seed in UInt64(1) ... 100 {
            for level in 1 ... 5 {
                let freeChoice = SanctuaryPerkChoice.generate(seed: seed, level: level, activePerks: []).offers
                XCTAssertEqual(
                    SanctuaryShopGenerator.generate(
                        seed: seed, level: level, rerollIndex: 0, unlockedSpellIds: standardIds,
                        activePerks: [], freeChoicePerks: freeChoice),
                    SanctuaryShopGenerator.generate(
                        seed: seed, level: level, unlockedSpellIds: standardIds,
                        activePerks: [], freeChoicePerks: freeChoice),
                    "seed \(seed) level \(level)")
            }
        }
    }

    func testIndexOneIsPureAndDiffersFromIndexZero() {
        for seed in UInt64(1) ... 100 {
            for level in 1 ... 5 {
                let freeChoice = SanctuaryPerkChoice.generate(seed: seed, level: level, activePerks: []).offers
                func draw(_ index: Int) -> SanctuaryShopInventory {
                    SanctuaryShopGenerator.generate(
                        seed: seed, level: level, rerollIndex: index, unlockedSpellIds: standardIds,
                        activePerks: [], freeChoicePerks: freeChoice)
                }
                XCTAssertEqual(draw(1), draw(1), "seed \(seed) level \(level)")
                XCTAssertNotEqual(draw(1).offers, draw(0).offers, "seed \(seed) level \(level)")
            }
        }
    }

    // MARK: - CaveRun.rerollSanctuaryShop

    func testRerollDeductsPriceKeepsCountsPerKindAndPricesInRange() throws {
        for seed in DailyWorld.seeds {
            var run = try enterSanctuary(seed: seed, gold: 100)
            let before = try visit(of: run).shopInventory

            XCTAssertEqual(run.rerollSanctuaryShop(unlockedSpellIds: standardIds), .rerolled, "seed \(seed)")

            let after = try visit(of: run)
            XCTAssertEqual(run.runGold, 100 - SanctuaryVisit.rerollPrice, "seed \(seed)")
            XCTAssertTrue(after.isRerollUsed, "seed \(seed)")
            for kind in SanctuaryShopItem.Kind.allCases {
                XCTAssertEqual(
                    offers(of: kind, in: after.shopInventory).count, offers(of: kind, in: before).count,
                    "seed \(seed) \(kind)")
                for offer in offers(of: kind, in: after.shopInventory) {
                    XCTAssertTrue(priceRange(of: kind).contains(offer.price), "seed \(seed) \(offer.id)")
                }
            }
        }
    }

    func testRerollChangesUnsoldOffersAndMarksUsed() throws {
        var run = try enterSanctuary()
        let before = try visit(of: run)
        XCTAssertFalse(before.isRerollUsed)
        XCTAssertEqual(before.rerollIndex, 0)

        XCTAssertEqual(run.rerollSanctuaryShop(unlockedSpellIds: standardIds), .rerolled)

        let after = try visit(of: run)
        XCTAssertTrue(after.isRerollUsed)
        XCTAssertEqual(after.rerollIndex, SanctuaryVisit.maximumRerollIndex)
        for kind in SanctuaryShopItem.Kind.allCases {
            XCTAssertNotEqual(
                offers(of: kind, in: after.shopInventory), offers(of: kind, in: before.shopInventory),
                "\(kind) offers did not change")
        }
        XCTAssertEqual(after.shopInventory.generationSeed, before.shopInventory.generationSeed)
        XCTAssertEqual(after.perkChoice, before.perkChoice)
    }

    func testSecondRerollIsRefusedAndChangesNothing() throws {
        var run = try enterSanctuary()
        XCTAssertEqual(run.rerollSanctuaryShop(unlockedSpellIds: standardIds), .rerolled)
        let before = RunState(run)

        XCTAssertEqual(run.rerollSanctuaryShop(unlockedSpellIds: standardIds), .alreadyUsed)

        XCTAssertEqual(RunState(run), before)
    }

    func testNineGoldIsRefusedAndChangesNothing() throws {
        var run = try enterSanctuary(gold: SanctuaryVisit.rerollPrice - 1)
        let before = RunState(run)

        XCTAssertEqual(run.rerollSanctuaryShop(unlockedSpellIds: standardIds), .insufficientGold)

        XCTAssertEqual(RunState(run), before)
        XCTAssertFalse(try visit(of: run).isRerollUsed)

        run.testSetRunGold(SanctuaryVisit.rerollPrice)
        XCTAssertEqual(run.rerollSanctuaryShop(unlockedSpellIds: standardIds), .rerolled)
        XCTAssertEqual(run.runGold, 0)
    }

    func testOutsideSanctuaryIsRefused() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, level: 1)
        run.testSetRunGold(100)
        let before = RunState(run)

        XCTAssertEqual(run.rerollSanctuaryShop(unlockedSpellIds: standardIds), .notInSanctuary)

        XCTAssertEqual(RunState(run), before)
        XCTAssertEqual(run.sanctuaryState, .notInSanctuary)
    }

    func testRefusalOrderPrefersAlreadyUsedOverGold() throws {
        var run = try enterSanctuary()
        XCTAssertEqual(run.rerollSanctuaryShop(unlockedSpellIds: standardIds), .rerolled)
        run.testSetRunGold(0)
        let before = RunState(run)

        XCTAssertEqual(run.rerollSanctuaryShop(unlockedSpellIds: standardIds), .alreadyUsed)

        XCTAssertEqual(RunState(run), before)

        var outside = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, level: 1)
        outside.testSetRunGold(0)
        XCTAssertEqual(outside.rerollSanctuaryShop(unlockedSpellIds: standardIds), .notInSanctuary)
    }

    func testBuyingOneWandLeavesTwoRerolledWands() throws {
        var run = try enterSanctuary(seed: DailyWorld.seed, level: 1)
        let bought = try XCTUnwrap(offers(of: .wand, in: try visit(of: run).shopInventory).first)
        XCTAssertEqual(bought.id, "wand:0")
        XCTAssertEqual(run.purchaseSanctuaryOffer(bought.id), .success(offer: bought))

        XCTAssertEqual(run.rerollSanctuaryShop(unlockedSpellIds: standardIds), .rerolled)

        let wands = offers(of: .wand, in: try visit(of: run).shopInventory)
        XCTAssertEqual(wands.map(\.id), ["wand:0", "wand:1"])
        let expected = offers(of: .wand, in: try candidates(of: run)).prefix(2)
        XCTAssertEqual(wands, Array(expected))
    }

    func testRerollDoesNotDependOnNonPerkPurchases() throws {
        for seed in DailyWorld.seeds {
            var buyer = try enterSanctuary(seed: seed)
            var other = try enterSanctuary(seed: seed)
            let shop = try visit(of: buyer).shopInventory
            let firstSpell = try XCTUnwrap(offers(of: .spell, in: shop).first)
            let firstWand = try XCTUnwrap(offers(of: .wand, in: shop).first)
            let firstFill = try XCTUnwrap(offers(of: .flaskFill, in: shop).first)
            XCTAssertEqual(buyer.purchaseSanctuaryOffer(firstWand.id), .success(offer: firstWand), "seed \(seed)")
            XCTAssertEqual(other.purchaseSanctuaryOffer(firstSpell.id), .success(offer: firstSpell), "seed \(seed)")
            XCTAssertEqual(other.purchaseSanctuaryOffer(firstFill.id), .success(offer: firstFill), "seed \(seed)")

            XCTAssertEqual(buyer.rerollSanctuaryShop(unlockedSpellIds: standardIds), .rerolled, "seed \(seed)")
            XCTAssertEqual(other.rerollSanctuaryShop(unlockedSpellIds: standardIds), .rerolled, "seed \(seed)")

            let buyerShop = try visit(of: buyer).shopInventory
            let otherShop = try visit(of: other).shopInventory
            for kind in SanctuaryShopItem.Kind.allCases {
                let first = offers(of: kind, in: buyerShop)
                let second = offers(of: kind, in: otherShop)
                let shorter = first.count <= second.count ? first : second
                let longer = first.count <= second.count ? second : first
                XCTAssertEqual(Array(longer.prefix(shorter.count)), shorter, "seed \(seed) \(kind)")
            }
        }
    }

    func testRerolledPerksExcludeHeldFreeChoiceAndCraftAnywhere() throws {
        var rerolledPerkCount = 0
        for (seed, buysPerk) in DailyWorld.seeds.flatMap({ [($0, false), ($0, true)] }) {
            var run = try enterSanctuary(seed: seed)
            let freeChoice = try visit(of: run).perkChoice.offers
            if let free = freeChoice.first {
                XCTAssertEqual(run.takeSanctuaryPerk(free), .taken(free), "seed \(seed)")
            }
            let shopPerk = offers(of: .perk, in: try visit(of: run).shopInventory).first
            if buysPerk, let shopPerk {
                XCTAssertEqual(run.purchaseSanctuaryOffer(shopPerk.id), .success(offer: shopPerk), "seed \(seed)")
            }
            let perkCountBefore = offers(of: .perk, in: try visit(of: run).shopInventory).count

            XCTAssertEqual(run.rerollSanctuaryShop(unlockedSpellIds: standardIds), .rerolled, "seed \(seed)")

            let perks: [PerkType] = offers(of: .perk, in: try visit(of: run).shopInventory).compactMap { offer in
                guard case .perk(let perk) = offer.item else { return nil }
                return perk
            }
            XCTAssertEqual(perks.count, perkCountBefore, "seed \(seed)")
            rerolledPerkCount += perks.count
            for perk in perks {
                XCTAssertFalse(run.activePerks.contains(perk), "seed \(seed) offers held \(perk)")
                XCTAssertFalse(freeChoice.contains(perk), "seed \(seed) offers free-choice \(perk)")
                XCTAssertNotEqual(perk, .craftAnywhere, "seed \(seed)")
            }
        }
        XCTAssertGreaterThan(rerolledPerkCount, 0, "the sweep never rerolled a perk offer")
    }

    func testRerolledIdsAreUniqueAndOrdinalsInsideCounts() throws {
        for seed in DailyWorld.seeds {
            for purchases in [[], ["wand:0"], ["wand:1", "flask:0"]] {
                var run = try enterSanctuary(seed: seed)
                for id in purchases {
                    let offer = try XCTUnwrap(try visit(of: run).shopInventory.offers.first { $0.id == id })
                    XCTAssertEqual(run.purchaseSanctuaryOffer(id), .success(offer: offer), "seed \(seed) \(id)")
                }

                XCTAssertEqual(run.rerollSanctuaryShop(unlockedSpellIds: standardIds), .rerolled)

                let shop = try visit(of: run).shopInventory
                let ids = shop.offers.map(\.id)
                XCTAssertEqual(Set(ids).count, ids.count, "seed \(seed) after \(purchases)")
                let wandCount = offers(of: .wand, in: shop).count
                XCTAssertEqual(
                    ids.filter { $0.hasPrefix("wand:") }, (0 ..< wandCount).map { "wand:\($0)" },
                    "seed \(seed) after \(purchases)")
                let fillCount = offers(of: .flaskFill, in: shop).count
                XCTAssertEqual(
                    ids.filter { $0.hasPrefix("flask:") }, (0 ..< fillCount).map { "flask:\($0)" },
                    "seed \(seed) after \(purchases)")
            }
        }
    }

    func testSoldOutRerollChargesTenAndStaysEmpty() throws {
        var run = try enterSanctuary(gold: 100_000)
        for offer in try visit(of: run).shopInventory.offers {
            XCTAssertEqual(run.purchaseSanctuaryOffer(offer.id), .success(offer: offer), offer.id)
        }
        XCTAssertTrue(try visit(of: run).shopInventory.offers.isEmpty)
        let goldBefore = run.runGold

        XCTAssertEqual(run.rerollSanctuaryShop(unlockedSpellIds: standardIds), .rerolled)

        XCTAssertEqual(run.runGold, goldBefore - SanctuaryVisit.rerollPrice)
        XCTAssertTrue(try visit(of: run).shopInventory.offers.isEmpty)
        XCTAssertTrue(try visit(of: run).isRerollUsed)
    }

    func testNextSanctuaryAllowsRerollAgainAndFreeChoiceUnchanged() throws {
        var run = try enterSanctuary()
        let freeChoiceBefore = try visit(of: run).perkChoice
        XCTAssertEqual(run.rerollSanctuaryShop(unlockedSpellIds: standardIds), .rerolled)
        XCTAssertEqual(try visit(of: run).perkChoice, freeChoiceBefore)

        var nextLevel = try XCTUnwrap(run.exitSanctuary())
        nextLevel.levelComplete = true
        var nextSanctuary = try XCTUnwrap(nextLevel.nextLevel(unlockedSpellIds: standardIds))
        nextSanctuary.testSetRunGold(100)
        XCTAssertFalse(try visit(of: nextSanctuary).isRerollUsed)
        XCTAssertEqual(try visit(of: nextSanctuary).rerollIndex, 0)

        XCTAssertEqual(nextSanctuary.rerollSanctuaryShop(unlockedSpellIds: standardIds), .rerolled)
        XCTAssertEqual(nextSanctuary.runGold, 100 - SanctuaryVisit.rerollPrice)
    }
}

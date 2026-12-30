/// The free perk a sanctuary visit offers: generation on entry, the one take,
/// every refusal, and what the choice leaves alone (exit, purchases, wand regen).
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class SanctuaryPerkChoiceTests: XCTestCase {

    // MARK: - Helpers

    private let allSpellIds = RecipeRegistry.standard.recipes.map { $0.id }

    /// Perks the generator can offer: every perk but `craftAnywhere`.
    private let offerablePerks = PerkType.allCases.filter { $0 != .craftAnywhere }

    /// What a refused call must leave as it was: the run's perks, health, gold,
    /// wands and their regen baseline, sanctuary state and session digest.
    /// `CaveRun` itself is not `Equatable`.
    private struct RunFacts: Equatable {
        let level: Int
        let tick: UInt64
        let healthThousandths: Int
        let runGold: Int
        let activePerks: Set<PerkType>
        let wands: [Wand]
        let baseWandManaRegen: [UInt8]
        let sanctuaryState: SanctuaryState
        let digest: UInt64

        init(_ run: CaveRun) {
            level = run.level
            tick = run.currentTick
            healthThousandths = run.healthThousandths
            runGold = run.runGold
            activePerks = run.activePerks
            wands = run.wands
            baseWandManaRegen = run.baseWandManaRegen
            sanctuaryState = run.sanctuaryState
            digest = run.sessionDigest
        }
    }

    /// A run at `level` that has just completed it and entered the sanctuary.
    /// `configure` edits the run first (perks, wand regen).
    private func enterSanctuary(
        seed: UInt64 = DailyWorld.seed,
        level: Int = 1,
        modifiers: RunModifiers = [],
        configure: (inout CaveRun) -> Void = { _ in }
    ) throws -> CaveRun {
        var run = try CaveRun(seed: seed, width: 256, height: 128, level: level, modifiers: modifiers)
        configure(&run)
        run.levelComplete = true
        return try XCTUnwrap(run.nextLevel(unlockedSpellIds: allSpellIds))
    }

    private func visit(of run: CaveRun) throws -> SanctuaryVisit {
        guard case .inSanctuary(let visit) = run.sanctuaryState else {
            XCTFail("Expected a sanctuary run")
            throw XCTestError(.failureWhileWaiting)
        }
        return visit
    }

    /// The first seed whose level-1 choice (no perks held) offers `perk`.
    private func seedOffering(_ perk: PerkType) throws -> UInt64 {
        let seed = (0..<500 as Range<UInt64>).lazy.map { DailyWorld.seed &+ $0 }.first {
            SanctuaryPerkChoice.generate(seed: $0, level: 1, activePerks: []).offers.contains(perk)
        }
        return try XCTUnwrap(seed, "none of the 500 seeds from \(DailyWorld.seed) offers \(perk)")
    }

    // MARK: - Generation on entry

    func testEntryOffersMatchGeneratorAtRunLevel() throws {
        let run = try enterSanctuary(seed: DailyWorld.seed, level: 1)
        let choice = try visit(of: run).perkChoice
        let expected = PerkGenerator.generate(seed: DailyWorld.seed, level: 1, unlockedPerkPool: PerkType.allCases).map(\.type)
        XCTAssertEqual(choice.offers, expected)
        XCTAssertEqual(choice.offers.count, 3)
        XCTAssertNil(choice.taken)
        XCTAssertTrue(choice.isOpen)
        XCTAssertEqual(choice, SanctuaryPerkChoice.generate(seed: DailyWorld.seed, level: 1, activePerks: []))
    }

    func testDifferentLevelOffersThatLevelsChoice() throws {
        var distinct: Set<[PerkType]> = []
        for level in 1...6 {
            let run = try enterSanctuary(seed: DailyWorld.seed, level: level)
            let offers = try visit(of: run).perkChoice.offers
            XCTAssertEqual(offers, PerkGenerator.generate(seed: DailyWorld.seed, level: level,
                                                          unlockedPerkPool: PerkType.allCases).map(\.type),
                           "level \(level)")
            distinct.insert(offers)
        }
        XCTAssertGreaterThan(distinct.count, 1, "the run level feeds the generator")
    }

    func testActivePerkIsNeverOffered() throws {
        let held: Set<PerkType> = [.maxHealth, .goldMagnet, .fireImmunity]
        for seed in DailyWorld.seeds {
            let run = try enterSanctuary(seed: seed) { $0.activePerks = held }
            let offers = try visit(of: run).perkChoice.offers
            XCTAssertEqual(offers.count, 3, "seed \(seed)")
            XCTAssertTrue(held.isDisjoint(with: offers), "seed \(seed): \(offers)")
        }
    }

    func testPoolSizesGiveMatchingOfferCounts() throws {
        XCTAssertEqual(offerablePerks.count, 12)
        for remaining in [3, 2, 1, 0] {
            let held = Set(offerablePerks.prefix(12 - remaining))
            let run = try enterSanctuary { $0.activePerks = held }
            let choice = try visit(of: run).perkChoice
            XCTAssertEqual(choice.offers.count, remaining, "\(remaining) perks left")
            XCTAssertEqual(Set(choice.offers), Set(offerablePerks.suffix(remaining)), "\(remaining) perks left")
            XCTAssertNil(choice.taken)
        }
    }

    func testAllPerksActiveGivesEmptyChoice() throws {
        let run = try enterSanctuary { $0.activePerks = Set(PerkType.allCases) }
        let choice = try visit(of: run).perkChoice
        XCTAssertEqual(choice, .empty)
        XCTAssertFalse(choice.isOpen)
        var taking = run
        XCTAssertEqual(taking.takeSanctuaryPerk(.maxHealth), .notOffered)
    }

    func testNoSanctuaryRunHasNoChoice() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, level: 1, modifiers: .noSanctuary)
        run.levelComplete = true
        var next = try XCTUnwrap(run.nextLevel(unlockedSpellIds: allSpellIds))
        XCTAssertEqual(next.sanctuaryState, .notInSanctuary)
        let before = RunFacts(next)
        XCTAssertEqual(next.takeSanctuaryPerk(.maxHealth), .notInSanctuary)
        XCTAssertEqual(RunFacts(next), before)
    }

    // MARK: - The take

    func testTakeAppliesPerkAndMarksTaken() throws {
        let seed = try seedOffering(.maxHealth)
        var run = try enterSanctuary(seed: seed)
        let offers = try visit(of: run).perkChoice.offers
        run.testSetHealth(50)
        XCTAssertFalse(run.activePerks.contains(.maxHealth))

        XCTAssertEqual(run.takeSanctuaryPerk(.maxHealth), .taken(.maxHealth))

        XCTAssertTrue(run.activePerks.contains(.maxHealth))
        XCTAssertEqual(run.effectiveMaxHealth, CaveRun.maxHealthCeiling)
        XCTAssertEqual(run.health, 50 + CaveRun.maxHealthPerkBonus, "the one-time heal of the perk")
        let choice = try visit(of: run).perkChoice
        XCTAssertEqual(choice.taken, .maxHealth)
        XCTAssertEqual(choice.offers, offers)
        XCTAssertFalse(choice.isOpen)

        XCTAssertEqual(run.takeSanctuaryPerk(.maxHealth), .alreadyTaken)
        XCTAssertEqual(run.health, 50 + CaveRun.maxHealthPerkBonus, "healing happens once")
    }

    func testSecondTakeIsRefusedAndRunUnchanged() throws {
        var run = try enterSanctuary()
        let offers = try visit(of: run).perkChoice.offers
        XCTAssertEqual(run.takeSanctuaryPerk(offers[0]), .taken(offers[0]))
        let before = RunFacts(run)
        XCTAssertEqual(run.takeSanctuaryPerk(offers[1]), .alreadyTaken)
        XCTAssertEqual(run.takeSanctuaryPerk(offers[0]), .alreadyTaken)
        XCTAssertEqual(RunFacts(run), before)
    }

    func testNotOfferedTakeIsRefusedAndRunUnchanged() throws {
        var run = try enterSanctuary()
        let offers = try visit(of: run).perkChoice.offers
        let notOffered = try XCTUnwrap(PerkType.allCases.first { !offers.contains($0) })
        let before = RunFacts(run)
        XCTAssertEqual(run.takeSanctuaryPerk(notOffered), .notOffered)
        XCTAssertEqual(RunFacts(run), before)
        XCTAssertNil(try visit(of: run).perkChoice.taken)
    }

    func testTakeOnALevelIsRefusedAndRunUnchanged() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, level: 1)
        let before = RunFacts(run)
        XCTAssertEqual(run.takeSanctuaryPerk(.maxHealth), .notInSanctuary)
        XCTAssertEqual(RunFacts(run), before)
    }

    func testTakeAfterExitIsRefusedAndRunUnchanged() throws {
        var sanctuary = try enterSanctuary()
        let offers = try visit(of: sanctuary).perkChoice.offers
        var next = try XCTUnwrap(sanctuary.exitSanctuary())
        let before = RunFacts(next)
        XCTAssertEqual(next.takeSanctuaryPerk(offers[0]), .notInSanctuary)
        XCTAssertEqual(RunFacts(next), before)
    }

    func testAlreadyActiveOfferIsRefusedAndRunUnchanged() throws {
        var run = try enterSanctuary()
        let offers = try visit(of: run).perkChoice.offers
        run.activePerks.insert(offers[0])
        let before = RunFacts(run)
        XCTAssertEqual(run.takeSanctuaryPerk(offers[0]), .alreadyActive)
        XCTAssertEqual(RunFacts(run), before)
        XCTAssertNil(try visit(of: run).perkChoice.taken)
    }

    // MARK: - Exit and purchases

    func testExitAfterTakeKeepsPerk() throws {
        let seed = try seedOffering(.maxHealth)
        var run = try enterSanctuary(seed: seed)
        XCTAssertEqual(run.takeSanctuaryPerk(.maxHealth), .taken(.maxHealth))
        let next = try XCTUnwrap(run.exitSanctuary())
        XCTAssertTrue(next.activePerks.contains(.maxHealth))
        XCTAssertEqual(next.effectiveMaxHealth, CaveRun.maxHealthCeiling)
        XCTAssertEqual(next.sanctuaryState, .notInSanctuary)
    }

    func testExitWithoutTakeKeepsPerksAndNextSanctuaryHasFreshChoice() throws {
        var first = try enterSanctuary { $0.activePerks = [.goldMagnet] }
        var next = try XCTUnwrap(first.exitSanctuary())
        XCTAssertEqual(next.activePerks, [.goldMagnet])
        XCTAssertEqual(next.level, 2)

        next.levelComplete = true
        let second = try XCTUnwrap(next.nextLevel(unlockedSpellIds: allSpellIds))
        let choice = try visit(of: second).perkChoice
        XCTAssertEqual(choice, SanctuaryPerkChoice.generate(seed: next.seed, level: 2, activePerks: [.goldMagnet]))
        XCTAssertNil(choice.taken)
        XCTAssertTrue(choice.isOpen)
        XCTAssertFalse(choice.offers.contains(.goldMagnet))
    }

    func testPurchaseKeepsPerkChoice() throws {
        var run = try enterSanctuary()
        run.testSetRunGold(100_000)
        let opened = try visit(of: run).perkChoice
        let spell = try XCTUnwrap(try visit(of: run).shopInventory.offers.first { $0.kind == .spell })
        XCTAssertEqual(run.purchaseSanctuaryOffer(spell.id), .success(offer: spell))
        XCTAssertEqual(try visit(of: run).perkChoice, opened, "an open choice survives a purchase")

        XCTAssertEqual(run.takeSanctuaryPerk(opened.offers[0]), .taken(opened.offers[0]))
        let taken = try visit(of: run).perkChoice
        let offeredWand = try XCTUnwrap(try visit(of: run).shopInventory.offers.first { $0.kind == .wand })
        XCTAssertEqual(run.purchaseSanctuaryOffer(offeredWand.id), .success(offer: offeredWand))
        XCTAssertEqual(try visit(of: run).perkChoice, taken, "a taken choice survives a purchase")
        let shopPerk = try XCTUnwrap(try visit(of: run).shopInventory.offers.first { $0.kind == .perk })
        XCTAssertEqual(run.purchaseSanctuaryOffer(shopPerk.id), .success(offer: shopPerk))
        XCTAssertEqual(try visit(of: run).perkChoice, taken, "a bought perk leaves the taken choice alone")
        XCTAssertEqual(taken.taken, opened.offers[0])
    }

    // MARK: - Wand regen

    func testShopWandAfterPerkKeepsOfferRegenAcrossExit() throws {
        var run = try enterSanctuary {
            $0.wands[0].manaRegenPerTick = 4
            XCTAssertTrue($0.selectPerk(.maxHealth))
        }
        run.testSetRunGold(100_000)
        let offeredWand = try XCTUnwrap(try visit(of: run).shopInventory.offers.first { $0.kind == .wand })
        guard case .wand(let wand) = offeredWand.item else { return XCTFail(offeredWand.id) }
        let offerRegen = wand.manaRegenPerTick
        XCTAssertNotEqual(offerRegen, 4, "the bought wand's regen differs from the replaced one")

        XCTAssertEqual(run.purchaseSanctuaryOffer(offeredWand.id), .success(offer: offeredWand))
        XCTAssertEqual(run.wands[0].manaRegenPerTick, offerRegen)
        XCTAssertEqual(run.baseWandManaRegen[0], offerRegen)

        let next = try XCTUnwrap(run.exitSanctuary())
        XCTAssertEqual(next.wands[0].manaRegenPerTick, offerRegen, "exit does not restore the replaced wand's regen")
        XCTAssertEqual(next.baseWandManaRegen[0], offerRegen)
    }

    func testShopWandUnderFasterManaRegenIsBoostedOnce() throws {
        let seed = try seedOffering(.fasterManaRegen)
        var run = try enterSanctuary(seed: seed) { $0.wands[0].manaRegenPerTick = 4 }
        XCTAssertEqual(run.takeSanctuaryPerk(.fasterManaRegen), .taken(.fasterManaRegen))
        XCTAssertEqual(run.wands[0].manaRegenPerTick, FasterManaRegenEffect.boostedRegen(4))

        run.testSetRunGold(100_000)
        let offeredWand = try XCTUnwrap(try visit(of: run).shopInventory.offers.first { $0.kind == .wand })
        guard case .wand(let wand) = offeredWand.item else { return XCTFail(offeredWand.id) }
        let offerRegen = wand.manaRegenPerTick
        XCTAssertEqual(run.purchaseSanctuaryOffer(offeredWand.id), .success(offer: offeredWand))
        let boosted = FasterManaRegenEffect.boostedRegen(offerRegen)
        XCTAssertGreaterThan(boosted, offerRegen)
        XCTAssertLessThan(boosted, FasterManaRegenEffect.boostedRegen(boosted), "a second boost would show")
        XCTAssertEqual(run.wands[0].manaRegenPerTick, boosted)
        XCTAssertEqual(run.baseWandManaRegen[0], offerRegen)

        let next = try XCTUnwrap(run.exitSanctuary())
        XCTAssertEqual(next.wands[0].manaRegenPerTick, boosted, "exit boosts the offer wand once")
        XCTAssertEqual(next.baseWandManaRegen[0], offerRegen)
    }

    /// Pins that buying a wand moves the regen baseline to the bought wand: a
    /// saved and restored run holds one boost over the bought wand's regen, and
    /// reapplying the perks never stacks another or reverts to the old wand.
    func testRestoredShopWandUnderFasterManaRegenStaysSingleBoostAcrossReapplies() throws {
        let seed = try seedOffering(.fasterManaRegen)
        var run = try enterSanctuary(seed: seed) { $0.wands[0].manaRegenPerTick = 4 }
        XCTAssertEqual(run.takeSanctuaryPerk(.fasterManaRegen), .taken(.fasterManaRegen))

        run.testSetRunGold(100_000)
        let offeredWand = try XCTUnwrap(try visit(of: run).shopInventory.offers.first { $0.kind == .wand })
        guard case .wand(let wand) = offeredWand.item else { return XCTFail(offeredWand.id) }
        let offerRegen = wand.manaRegenPerTick
        let boosted = FasterManaRegenEffect.boostedRegen(offerRegen)
        XCTAssertNotEqual(boosted, FasterManaRegenEffect.boostedRegen(4), "the replaced wand's boost would show")
        XCTAssertNotEqual(FasterManaRegenEffect.boostedRegen(boosted), boosted, "a second boost would show")
        XCTAssertEqual(run.purchaseSanctuaryOffer(offeredWand.id), .success(offer: offeredWand))

        let codec = SaveCodec()
        var restored = try CaveRun.restore(from: codec.decodeRun(codec.encodeRun(run)))
        XCTAssertEqual(restored.wands[0].manaRegenPerTick, boosted)
        XCTAssertEqual(restored.baseWandManaRegen[0], offerRegen)
        for _ in 0..<2 {
            restored.reapplyActivePerks()
            XCTAssertEqual(restored.wands[0].manaRegenPerTick, boosted)
            XCTAssertEqual(restored.baseWandManaRegen[0], offerRegen)
        }
    }
}

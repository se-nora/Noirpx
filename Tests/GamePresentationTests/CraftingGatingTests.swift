// CraftingGatingTests.swift
// Unit tests for the crafting gating rule

import XCTest
import SimulationCore
import GamePresentation

final class CraftingGatingTests: XCTestCase {

    private let sanctuary = SanctuaryState.inSanctuary(SanctuaryVisit(
        level: 2,
        shopInventory: SanctuaryShopInventory(
            spellOffers: [],
            wandOffer: SanctuaryShopOffer(id: "wand:0", spell: nil, wand: Wand(), price: 50),
            generationSeed: 42
        ),
        enteredAtTick: 100,
        perkChoice: .empty
    ))

    func testAllowedInSanctuaryWithoutThePerk() {
        XCTAssertTrue(CraftingGating.isAllowed(outcome: .playing, sanctuaryState: sanctuary, perks: []))
    }

    func testAllowedDuringPlayOnlyWithCraftAnywhere() {
        XCTAssertTrue(CraftingGating.isAllowed(
            outcome: .playing, sanctuaryState: .notInSanctuary, perks: [.craftAnywhere]))
        XCTAssertFalse(CraftingGating.isAllowed(
            outcome: .playing, sanctuaryState: .notInSanctuary, perks: []))
        for perk in PerkType.allCases where perk != .craftAnywhere {
            XCTAssertFalse(CraftingGating.isAllowed(
                outcome: .playing, sanctuaryState: .notInSanctuary, perks: [perk]), "\(perk)")
        }
    }

    func testRefusedAfterDeathAndWithoutARun() {
        for outcome in [CaveRun.Outcome.died, nil] {
            XCTAssertFalse(CraftingGating.isAllowed(
                outcome: outcome, sanctuaryState: .notInSanctuary, perks: [.craftAnywhere]))
            XCTAssertFalse(CraftingGating.isAllowed(
                outcome: outcome, sanctuaryState: sanctuary, perks: []))
        }
    }
}

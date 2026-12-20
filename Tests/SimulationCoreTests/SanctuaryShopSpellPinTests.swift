/// Pins the sanctuary shop's spell offers (ids, order, prices) for a spread of
/// seeds and levels, so a change to the shop's other offer kinds cannot move
/// the spell draw. The table was recorded from the spell-and-one-wand shop
/// before the other kinds existed; it is never re-recorded.
@testable import SimulationCore
import XCTest

final class SanctuaryShopSpellPinTests: XCTestCase {

    private static let seeds: [UInt64] = [1, 7, 42, 9001]
    private static let levels = 1 ... 5

    private struct PinnedOffer: Equatable {
        let id: String
        let price: Int

        init(_ id: String, _ price: Int) {
            self.id = id
            self.price = price
        }
    }

    private static let expected: [UInt64: [Int: [PinnedOffer]]] = [
        1: [
            1: [.init("spell:steam_cloud", 24), .init("spell:speed_up", 17), .init("spell:double_cast", 24)],
            2: [
                .init("spell:gunpowder_blast", 17), .init("spell:draw_many", 24), .init("spell:dig_bolt", 96),
                .init("spell:speed_up", 80), .init("spell:trigger", 43),
            ],
            3: [.init("spell:blood_boil", 24), .init("spell:heavy_shot", 96), .init("spell:trigger", 80)],
            4: [
                .init("spell:heavy_shot", 96), .init("spell:acid_spray", 80), .init("spell:golden_touch", 43),
                .init("spell:dig_bolt", 52),
            ],
            5: [
                .init("spell:dig_bolt", 80), .init("spell:trigger", 43), .init("spell:acid_spray", 52),
                .init("spell:blood_boil", 76),
            ],
        ],
        7: [
            1: [
                .init("spell:trigger", 34), .init("spell:magic_missile", 87), .init("spell:divide_by", 66),
                .init("spell:heavy_shot", 43), .init("spell:lava_lob", 83),
            ],
            2: [
                .init("spell:blood_boil", 87), .init("spell:magic_missile", 66), .init("spell:lava_lob", 43),
                .init("spell:speed_up", 83),
            ],
            3: [
                .init("spell:timer", 66), .init("spell:magic_missile", 43), .init("spell:lava_lob", 83),
                .init("spell:damage_plus", 57), .init("spell:trigger", 37),
            ],
            4: [.init("spell:lava_lob", 43), .init("spell:firebolt", 83), .init("spell:acid_spray", 57)],
            5: [.init("spell:multicast", 83), .init("spell:steam_cloud", 57), .init("spell:divide_by", 37)],
        ],
        42: [
            1: [.init("spell:timer", 91), .init("spell:waterjet", 20), .init("spell:steam_cloud", 92)],
            2: [
                .init("spell:draw_many", 20), .init("spell:golden_touch", 92), .init("spell:trigger", 39),
                .init("spell:firebolt", 13),
            ],
            3: [
                .init("spell:draw_many", 92), .init("spell:acid_spray", 39), .init("spell:dig_bolt", 13),
                .init("spell:waterjet", 11), .init("spell:multicast", 46),
            ],
            4: [.init("spell:dig_bolt", 39), .init("spell:magic_missile", 13), .init("spell:acid_spray", 11)],
            5: [
                .init("spell:blood_boil", 13), .init("spell:acid_spray", 11), .init("spell:heavy_shot", 46),
                .init("spell:timer", 80),
            ],
        ],
        9001: [
            1: [
                .init("spell:steam_cloud", 79), .init("spell:trigger", 75), .init("spell:golden_touch", 82),
                .init("spell:double_cast", 69),
            ],
            2: [.init("spell:waterjet", 75), .init("spell:golden_touch", 82), .init("spell:divide_by", 69)],
            3: [
                .init("spell:blood_boil", 82), .init("spell:gunpowder_blast", 69), .init("spell:draw_many", 57),
                .init("spell:timer", 52), .init("spell:firebolt", 49),
            ],
            4: [
                .init("spell:damage_plus", 69), .init("spell:divide_by", 57), .init("spell:dig_bolt", 52),
                .init("spell:lava_lob", 49), .init("spell:gunpowder_blast", 21),
            ],
            5: [.init("spell:golden_touch", 57), .init("spell:steam_cloud", 52), .init("spell:multicast", 49)],
        ],
    ]

    private func pinnedSpells(seed: UInt64, level: Int) -> [PinnedOffer] {
        let inventory = SanctuaryShopGenerator.generate(
            seed: seed,
            level: level,
            unlockedSpellIds: RecipeRegistry.standard.recipes.map(\.id),
            activePerks: [],
            freeChoicePerks: []
        )
        return inventory.offers.filter { $0.kind == .spell }.map { PinnedOffer($0.id, $0.price) }
    }

    func testSpellDrawMatchesPinnedTable() {
        for seed in Self.seeds {
            for level in Self.levels {
                XCTAssertEqual(
                    pinnedSpells(seed: seed, level: level), Self.expected[seed]?[level], "seed \(seed) level \(level)")
            }
        }
    }
}

@testable import SimulationCore
import XCTest

final class WandPartLootTests: XCTestCase {
    private let chanceKinds: [Creature.Kind] = [.crawler, .basher]
    private let loadoutKinds: [Creature.Kind] = [.spitling, .burstback, .turretmoth]

    private func rolled(_ loot: WandPartLoot, seed: UInt64, limit: Int = 3) -> [WandPart] {
        loot.parts(seed: seed, level: 1, creatureId: 1, limit: limit)
    }

    private func part(_ partType: WandPartType, tier: UInt8, id: String = "") -> WandPart {
        WandPart(partType: partType, tier: tier, partId: id)
    }

    private func expectedChances(_ dropChance: Double) -> WandPartLoot {
        let tiers: [UInt8: Int] = [0: 70, 1: 25, 2: 5]
        return .chances([
            WandPartDropEntry(partType: .core, tierWeights: tiers, dropChance: dropChance),
            WandPartDropEntry(partType: .grip, tierWeights: tiers, dropChance: dropChance),
            WandPartDropEntry(partType: .emitter, tierWeights: tiers, dropChance: dropChance),
        ])
    }

    private func expectedLoadout(core: UInt8, grip: UInt8, emitter: UInt8) -> [WandPart] {
        [part(.core, tier: core), part(.grip, tier: grip), part(.emitter, tier: emitter)]
    }

    private var expectedLoadouts: [Creature.Kind: [WandPart]] {
        [
            .spitling: expectedLoadout(core: 0, grip: 0, emitter: 0),
            .burstback: expectedLoadout(core: 0, grip: 1, emitter: 0),
            .turretmoth: expectedLoadout(core: 1, grip: 0, emitter: 1),
        ]
    }

    func testTablePinsWhichSpeciesHaveChancesLoadoutsOrNothing() {
        var expected: [Creature.Kind: WandPartLoot] = [
            .crawler: expectedChances(0.10),
            .basher: expectedChances(0.20),
        ]
        for (kind, templates) in expectedLoadouts {
            expected[kind] = .carriedLoadout(templates)
        }

        for kind in Creature.Kind.allCases {
            let loot = WandPartDropTable.loot(for: kind)
            XCTAssertEqual(loot, expected[kind] ?? WandPartLoot.none, "\(kind)")
            switch loot {
            case .none:
                break
            case .chances(let entries):
                XCTAssertTrue(entries.allSatisfy { $0.tierWeights.keys.allSatisfy { $0 <= 2 } }, "\(kind)")
            case .carriedLoadout(let templates):
                XCTAssertTrue(templates.allSatisfy { $0.flags.isEmpty && $0.tier <= 2 }, "\(kind)")
            }
        }
    }

    func testLoadoutSpeciesDropOneToThreeDistinctLoadoutParts() throws {
        for kind in loadoutKinds {
            let templates = try XCTUnwrap(expectedLoadouts[kind])
            var counts: Set<Int> = []
            for seed: UInt64 in 0..<256 {
                let parts = rolled(WandPartDropTable.loot(for: kind), seed: seed)
                counts.insert(parts.count)
                XCTAssertEqual(Set(parts.map(\.partType.rawValue)).count, parts.count, "\(kind) seed \(seed)")
                for dropped in parts {
                    XCTAssertTrue(templates.contains {
                        $0.partType == dropped.partType && $0.tier == dropped.tier
                            && $0.statDeltas == dropped.statDeltas && $0.flags == dropped.flags
                    }, "\(kind) seed \(seed): \(dropped)")
                }
            }
            XCTAssertEqual(counts, [1, 2, 3], "\(kind)")
        }
    }

    func testChanceSpeciesYieldZeroAndPartBearingRollsAllTypesAndTiers() {
        for kind in chanceKinds {
            var sawNoParts = false
            var sawParts = false
            var types: Set<UInt8> = []
            var tiers: Set<UInt8> = []
            for seed: UInt64 in 0..<4096 {
                let parts = rolled(WandPartDropTable.loot(for: kind), seed: seed)
                sawNoParts = sawNoParts || parts.isEmpty
                sawParts = sawParts || !parts.isEmpty
                for dropped in parts {
                    types.insert(dropped.partType.rawValue)
                    tiers.insert(dropped.tier)
                    XCTAssertTrue(dropped.flags.isEmpty, "\(kind) seed \(seed)")
                }
            }
            XCTAssertTrue(sawNoParts, "\(kind)")
            XCTAssertTrue(sawParts, "\(kind)")
            XCTAssertEqual(types, [0, 1, 2], "\(kind)")
            XCTAssertEqual(tiers, [0, 1, 2], "\(kind)")
        }
    }

    func testZeroChanceNeverDropsFullChanceAlwaysDrops() {
        func single(_ dropChance: Double) -> WandPartLoot {
            .chances([WandPartDropEntry(partType: .grip,
                                        tierWeights: WandPartDropEntry.standardTierWeights,
                                        dropChance: dropChance)])
        }

        for seed: UInt64 in 0..<256 {
            XCTAssertEqual(rolled(single(0), seed: seed), [], "seed \(seed)")
            XCTAssertEqual(rolled(single(-1), seed: seed), [], "seed \(seed)")
            XCTAssertEqual(rolled(single(1), seed: seed).map(\.partType), [.grip], "seed \(seed)")
            XCTAssertEqual(rolled(single(2), seed: seed).map(\.partType), [.grip], "seed \(seed)")
        }
    }

    func testNonFiniteDropChanceNeverDrops() {
        for dropChance in [Double.nan, .infinity, -.infinity] {
            let loot = WandPartLoot.chances([WandPartDropEntry(partType: .core,
                                                               tierWeights: WandPartDropEntry.standardTierWeights,
                                                               dropChance: dropChance)])
            for seed: UInt64 in 0..<256 {
                XCTAssertEqual(rolled(loot, seed: seed), [], "\(dropChance) seed \(seed)")
            }
        }
    }

    func testEntryWithoutPositiveTierWeightIsSkipped() {
        let loot = WandPartLoot.chances([
            WandPartDropEntry(partType: .core, tierWeights: [:], dropChance: 1),
            WandPartDropEntry(partType: .grip, tierWeights: [0: 0, 1: -5], dropChance: 1),
            WandPartDropEntry(partType: .emitter, tierWeights: [2: 1], dropChance: 1),
        ])

        for seed: UInt64 in 0..<64 {
            XCTAssertEqual(rolled(loot, seed: seed), [part(.emitter, tier: 2, id: "part-L1-C1-0")], "seed \(seed)")
        }
    }

    func testNeverMoreThanThreePartsAndLimitTruncatesTail() {
        let fiveCertain = WandPartLoot.chances((0..<5).map { _ in
            WandPartDropEntry(partType: .core,
                              tierWeights: WandPartDropEntry.standardTierWeights,
                              dropChance: 1)
        })
        let tables = (chanceKinds + loadoutKinds).map { WandPartDropTable.loot(for: $0) } + [fiveCertain]

        for loot in tables {
            for seed: UInt64 in 0..<256 {
                let full = rolled(loot, seed: seed, limit: 3)
                XCTAssertLessThanOrEqual(full.count, 3)
                XCTAssertEqual(rolled(loot, seed: seed, limit: 100), full)
                XCTAssertEqual(rolled(loot, seed: seed, limit: -1), [])
                for limit in 0...4 {
                    let limited = rolled(loot, seed: seed, limit: limit)
                    XCTAssertLessThanOrEqual(limited.count, min(3, limit))
                    XCTAssertEqual(limited, Array(full.prefix(limit)), "seed \(seed) limit \(limit)")
                }
            }
        }
        XCTAssertEqual(rolled(fiveCertain, seed: 0).count, 3)
    }

    func testRollIsDeterministicAndPinsLiteralParts() {
        func pinned(_ kind: Creature.Kind, seed: UInt64) -> [WandPart] {
            let loot = WandPartDropTable.loot(for: kind)
            let first = loot.parts(seed: seed, level: 2, creatureId: 7, limit: 3)
            XCTAssertEqual(first, loot.parts(seed: seed, level: 2, creatureId: 7, limit: 3))
            return first
        }

        XCTAssertEqual(pinned(.spitling, seed: 6), [
            part(.emitter, tier: 0, id: "part-L2-C7-0"),
            part(.core, tier: 0, id: "part-L2-C7-1"),
            part(.grip, tier: 0, id: "part-L2-C7-2"),
        ])
        XCTAssertEqual(pinned(.crawler, seed: 0), [])
        XCTAssertEqual(pinned(.crawler, seed: 1), [part(.emitter, tier: 0, id: "part-L2-C7-0")])
        XCTAssertEqual(pinned(.crawler, seed: 26), [part(.grip, tier: 1, id: "part-L2-C7-0")])
        XCTAssertEqual(pinned(.crawler, seed: 31), [
            part(.grip, tier: 0, id: "part-L2-C7-0"),
            part(.emitter, tier: 0, id: "part-L2-C7-1"),
        ])
        XCTAssertEqual(pinned(.basher, seed: 0), [part(.core, tier: 0, id: "part-L2-C7-0")])
        XCTAssertEqual(pinned(.basher, seed: 2), [])
        XCTAssertEqual(pinned(.basher, seed: 14), [part(.grip, tier: 1, id: "part-L2-C7-0")])
        XCTAssertEqual(pinned(.basher, seed: 28), [
            part(.core, tier: 0, id: "part-L2-C7-0"),
            part(.grip, tier: 0, id: "part-L2-C7-1"),
        ])
    }

    func testChanceRollsMatchExplicitOracle() {
        let orderedTiers: [(tier: UInt8, weight: UInt64)] = [(0, 70), (1, 25), (2, 5)]
        let orderedTypes: [WandPartType] = [.core, .grip, .emitter]
        let thresholds: [(kind: Creature.Kind, threshold: UInt64)] = [(.crawler, 100_000), (.basher, 200_000)]

        for (kind, threshold) in thresholds {
            for seed: UInt64 in 0..<256 {
                var random = SplitMix64(seed: seed ^ 0x57414E4450415254)
                var expected: [WandPart] = []
                for partType in orderedTypes {
                    guard random.next() % 1_000_000 < threshold else { continue }
                    var roll = random.next() % 100
                    for (tier, weight) in orderedTiers {
                        if roll < weight {
                            expected.append(part(partType, tier: tier, id: "part-L1-C1-\(expected.count)"))
                            break
                        }
                        roll -= weight
                    }
                }

                XCTAssertEqual(rolled(WandPartDropTable.loot(for: kind), seed: seed), expected, "\(kind) seed \(seed)")
            }
        }
    }

    func testPartIdFormatAndLength() {
        XCTAssertEqual(WandPartLoot.partId(level: 3, creatureId: 17, index: 2), "part-L3-C17-2")
        let longest = WandPartLoot.partId(level: Int.max, creatureId: UInt64.max, index: 2)
        XCTAssertEqual(longest.utf8.count, 49)

        let parts = WandPartDropTable.loot(for: .spitling).parts(seed: 6, level: 4, creatureId: 90, limit: 3)
        XCTAssertEqual(parts.map(\.partId), ["part-L4-C90-0", "part-L4-C90-1", "part-L4-C90-2"])
    }
}

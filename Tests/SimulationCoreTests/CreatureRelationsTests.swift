/// Tests for `CreatureRelations`: the resolver over every kind pair, the
/// shipped species data pinned by id, the unaligned table, and the rule that
/// the rosters real runs spawn from never put hostile species together.
@testable import SimulationCore
import XCTest

final class CreatureRelationsTests: XCTestCase {
    /// Roster pairs allowed to be hostile, with the reason. The brood species
    /// share levels and bands with other factions, so they brawl there.
    static let rosterHostilityAllowlist: [(Creature.Kind, Creature.Kind, reason: String)] = {
        let neighbors: [(Creature.Kind, [Creature.Kind])] = [
            (.splitwing, [.basher, .bounder, .emberwing, .spitling, .chargeshade, .skitter, .burstback,
                          .turretmoth, .suicidegrub]),
            (.broodmaw, [.scuttler, .slimeskimmer, .spitling, .burstback, .turretmoth, .cowardmite]),
        ]
        return neighbors.flatMap { brood, others in
            others.map { (brood, $0, reason: "\(brood) is brood and brawls with its roster neighbors") }
        }
    }()

    private let shipped = CreatureRelations.shipped

    // MARK: - Resolver

    func testEveryKindPairResolvesAndIsSymmetric() {
        for relations in [CreatureRelations.shipped, CreatureRelations.unaligned] {
            for first in Creature.Kind.allCases {
                for second in Creature.Kind.allCases {
                    let forward = relations.relation(first, second)
                    let backward = relations.relation(second, first)
                    XCTAssertEqual(forward, backward, "\(first) vs \(second) is not symmetric")
                    if first == second {
                        XCTAssertEqual(forward, .allied, "\(first) is not allied with its own kind")
                    }
                }
            }
        }
    }

    func testEveryShippedKindHasAFaction() {
        for kind in Creature.Kind.allCases {
            XCTAssertNotNil(species(for: kind).faction, "\(kind) has no faction")
        }
    }

    func testInjectedTableResolvesFactionsAndPairs() {
        let relations = CreatureRelations(
            factions: [.crawler: .cavern, .basher: .cavern, .broodmite: .brood],
            neutralToPlayer: [.basher],
            hostilePairs: [(.brood, .cavern)])
        XCTAssertEqual(relations.relation(.crawler, .basher), .allied)
        XCTAssertEqual(relations.relation(.crawler, .broodmite), .hostile)
        XCTAssertEqual(relations.relation(.broodmite, .crawler), .hostile)
        XCTAssertEqual(relations.playerRelation(.basher), .neutral)
        XCTAssertEqual(relations.playerRelation(.crawler), .hostile)

        let noPairs = CreatureRelations(
            factions: [.crawler: .cavern, .broodmite: .brood], neutralToPlayer: [], hostilePairs: [])
        XCTAssertEqual(noPairs.relation(.crawler, .broodmite), .neutral)
        XCTAssertEqual(noPairs.relation(.broodmite, .crawler), .neutral)
    }

    func testKindWithoutFactionIsHostileToOtherKindsAndAlliedToItsOwn() {
        let relations = CreatureRelations(
            factions: [.crawler: .cavern, .basher: .cavern], neutralToPlayer: [], hostilePairs: [])
        XCTAssertEqual(relations.relation(.scuttler, .scuttler), .allied)
        XCTAssertEqual(relations.relation(.scuttler, .crawler), .hostile)
        XCTAssertEqual(relations.relation(.crawler, .scuttler), .hostile)
    }

    func testRelationsEquality() {
        XCTAssertEqual(CreatureRelations.shipped, CreatureRelations.shipped)
        XCTAssertNotEqual(CreatureRelations.shipped, CreatureRelations.unaligned)
        let aligned = CreatureRelations(factions: [.crawler: .cavern], neutralToPlayer: [], hostilePairs: [])
        let neutral = CreatureRelations(
            factions: [.crawler: .cavern], neutralToPlayer: [.crawler], hostilePairs: [])
        let warring = CreatureRelations(
            factions: [.crawler: .cavern], neutralToPlayer: [], hostilePairs: [(.cavern, .brood)])
        XCTAssertNotEqual(aligned, neutral)
        XCTAssertNotEqual(aligned, warring)
        XCTAssertEqual(warring, CreatureRelations(
            factions: [.crawler: .cavern], neutralToPlayer: [], hostilePairs: [(.brood, .cavern)]))
    }

    // MARK: - Shipped data, pinned by id

    func testShippedFactionsArePinnedById() {
        let broodKinds: Set<Creature.Kind> = [.broodmaw, .broodmite, .splitwing, .splitling]
        for kind in Creature.Kind.allCases {
            let expected: CreatureFaction = broodKinds.contains(kind) ? .brood : .cavern
            XCTAssertEqual(species(for: kind).faction, expected, "\(kind) has the wrong faction")
        }
    }

    func testShippedNeutralToPlayerIsExactlySkitter() {
        let neutralKinds = Creature.Kind.allCases.filter { species(for: $0).neutralToPlayer }
        XCTAssertEqual(neutralKinds, [.skitter])
        for kind in Creature.Kind.allCases {
            XCTAssertEqual(shipped.playerRelation(kind), kind == .skitter ? .neutral : .hostile,
                           "\(kind) has the wrong relation to the player")
        }
    }

    func testShippedHostilePairIsCavernAgainstBrood() {
        XCTAssertEqual(CreatureRelations.hostileFactionPairs.count, 1)
        XCTAssertEqual(CreatureRelations.hostileFactionPairs[0].0, .cavern)
        XCTAssertEqual(CreatureRelations.hostileFactionPairs[0].1, .brood)
        XCTAssertEqual(shipped.relation(.crawler, .broodmite), .hostile)
        XCTAssertEqual(shipped.relation(.broodmaw, .skitter), .hostile)
        XCTAssertEqual(shipped.relation(.crawler, .basher), .allied)
        XCTAssertEqual(shipped.relation(.broodmite, .splitling), .allied)
    }

    func testScuttlerIsAnOrdinaryCavernSpecies() {
        XCTAssertEqual(shipped.relation(.scuttler, .crawler), .allied)
        XCTAssertEqual(shipped.playerRelation(.scuttler), .hostile)
    }

    // MARK: - Unaligned

    func testUnalignedKeepsKindsApartAndNobodyNeutralToThePlayer() {
        let unaligned = CreatureRelations.unaligned
        for first in Creature.Kind.allCases {
            XCTAssertEqual(unaligned.playerRelation(first), .hostile, "\(first) is neutral to the player")
            for second in Creature.Kind.allCases {
                XCTAssertEqual(unaligned.relation(first, second), first == second ? .allied : .hostile,
                               "\(first) vs \(second)")
            }
        }
    }

    // MARK: - Rosters

    func testRosterSpeciesShareFactionOrAreAllowlisted() {
        for level in 1...CaveBiomeRoster.allSpecsCount {
            let kinds = CaveBiomeRoster.config(forLevel: level, height: 128).creatureRoster.map(\.kind)
            assertRosterIsPeaceful(kinds, label: "level \(level) roster")
        }
        for band in 0..<StreamedWorldGenerator.bandCount {
            let kinds = StreamedWorldGenerator.creatureRosterTable[band].map(\.kind)
            XCTAssertFalse(kinds.isEmpty, "streamed band \(band) has an empty roster")
            assertRosterIsPeaceful(kinds, label: "streamed band \(band) roster")
        }
    }

    private func assertRosterIsPeaceful(_ kinds: [Creature.Kind], label: String) {
        for first in kinds {
            for second in kinds where shipped.relation(first, second) == .hostile {
                let allowed = Self.rosterHostilityAllowlist.contains {
                    ($0.0 == first && $0.1 == second) || ($0.0 == second && $0.1 == first)
                }
                XCTAssertTrue(allowed, "\(label): \(first) and \(second) are hostile and not allowlisted")
            }
        }
    }
}

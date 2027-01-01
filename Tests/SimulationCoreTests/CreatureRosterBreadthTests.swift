import WorldTestSupport
import XCTest
@testable import SimulationCore

final class CreatureRosterBreadthTests: XCTestCase {
    struct Row: Hashable {
        let level: Int
        let kind: Creature.Kind
    }

    private let levels = 1...CaveBiomeRoster.allSpecsCount
    private let width = 1024
    private let height = 512

    /// Roster rows a measured sample of nine seeds never placed; the biome
    /// matrix in the creature documentation marks them. Another seed may place
    /// one, so the daily worlds only print their own list.
    static let caveRunRowGaps: Set<Row> = [
        Row(level: 1, kind: .slimeskimmer),
        Row(level: 4, kind: .slimeskimmer),
        Row(level: 6, kind: .slimeskimmer),
        Row(level: 2, kind: .skitter),
        Row(level: 3, kind: .emberwing),
        Row(level: 1, kind: .bounder),
        Row(level: 5, kind: .crystalstalker),
        Row(level: 8, kind: .crystalstalker),
    ]

    private func roster(level: Int) -> [CreatureRosterEntry] {
        CaveBiomeRoster.config(forLevel: level, height: height).creatureRoster
    }

    private var rosteredKinds: Set<Creature.Kind> {
        Set(levels.flatMap { roster(level: $0).map(\.kind) })
    }

    /// Rostered kinds plus everything a split of one of them produces.
    private var reachableKinds: Set<Creature.Kind> {
        withSplitChildren(rosteredKinds)
    }

    private func withSplitChildren(_ parents: Set<Creature.Kind>) -> Set<Creature.Kind> {
        var reachable = parents
        var pending = Array(reachable)
        while let kind = pending.popLast() {
            if let child = species(for: kind).splitProfile?.childKind, reachable.insert(child).inserted {
                pending.append(child)
            }
        }
        return reachable
    }

    func testRostersAndSplitsReachNineteenSpecies() {
        XCTAssertGreaterThanOrEqual(reachableKinds.count, 19, "reachable: \(reachableKinds)")
    }

    func testEverySpeciesIsDistinct() {
        var seen: [String: Creature.Kind] = [:]
        for kind in Creature.Kind.allCases {
            let entry = species(for: kind)
            let resistances = DamageType.allCases.map { entry.resistanceProfile.multiplier(for: $0) }
            let traits = [
                "\(entry.movementMode)", "\(entry.attackMode)",
                "\(resistances)", "\(entry.baseArmor)",
                "\(String(describing: entry.faction))",
                "\(entry.width)x\(entry.height)x\(entry.segmentCount)",
                "\(entry.goldDropCount)", "\(entry.lootTable)", "\(String(describing: entry.carriedFlask))",
            ].joined(separator: "|")
            if let other = seen.updateValue(kind, forKey: traits) {
                XCTFail("\(kind) and \(other) have the same traits: \(traits)")
            }
        }
    }

    func testNoTwoBiomesHoldTheSameSpecies() {
        for first in levels {
            for second in levels where second > first {
                XCTAssertNotEqual(Set(roster(level: first).map(\.kind)), Set(roster(level: second).map(\.kind)),
                                  "levels \(first) and \(second)")
            }
        }
    }

    /// Effective budgets stay within the spawner's global cap even at the top
    /// band's full weight, so it never rescales them.
    func testEffectiveBudgetsStayWithinTheGlobalCap() {
        for level in levels {
            let config = CaveBiomeRoster.config(forLevel: level, height: height)
            let scaling = buildBiomeSpawnTable(roster: config.creatureRoster, biomeBands: config.bands,
                                               biomeName: CaveBiomeRoster.biomeName(forLevel: level),
                                               level: level).budgetDepthScaling
            let total = config.creatureRoster.reduce(0) {
                $0 + Int((Double($1.countBudget) * $1.depthScaling * scaling).rounded())
            }
            XCTAssertLessThanOrEqual(total, 20, "level \(level)")
        }
    }

    /// Every run places only its level's rostered species, a broad mix of them
    /// over the daily worlds, and on level 1 no more attackers than the counts
    /// the roster gives them.
    func testCaveRunsPlaceABroadRosterAtEveryLevel() throws {
        try skipUnlessSlowTier()
        let attackerBudget = roster(level: 1).filter { canDamagePlayer($0.kind) }.reduce(0) { $0 + $1.countBudget }
        var placedByLevel: [Int: [Creature.Kind: Int]] = [:]
        for level in levels {
            var fewestSpecies = Int.max
            var fewestFootprints = Int.max
            for seed in DailyWorld.seeds {
                let run = try CaveRun(seed: seed, width: width, height: height, level: level)
                let kinds = run.creatures.map(\.kind)
                XCTAssertTrue(Set(kinds).isSubset(of: roster(level: level).map(\.kind)),
                              "seed \(seed) level \(level) places an unrostered species: \(Set(kinds))")
                if level == 1 {
                    XCTAssertLessThanOrEqual(kinds.filter(canDamagePlayer).count, attackerBudget, "seed \(seed)")
                }
                for kind in kinds {
                    placedByLevel[level, default: [:]][kind, default: 0] += 1
                }
                fewestSpecies = min(fewestSpecies, Set(kinds).count)
                fewestFootprints = min(fewestFootprints, footprints(Set(kinds)).count)
            }
            let placed = placedByLevel[level] ?? [:]
            XCTAssertGreaterThanOrEqual(placed.count, 4, "level \(level) species")
            XCTAssertGreaterThanOrEqual(footprints(Set(placed.keys)).count, 4, "level \(level) footprints")
            let summary = placed.sorted { "\($0.key)" < "\($1.key)" }.map { "\($0.key)=\($0.value)" }
            print("level \(level): \(placed.count) species, footprints \(footprints(Set(placed.keys)).sorted()), "
                  + "per-seed minimum \(fewestSpecies) species \(fewestFootprints) footprints, "
                  + summary.joined(separator: " "))
        }

        let placedAnywhere = Set(placedByLevel.values.flatMap(\.keys))
        let encountered = withSplitChildren(placedAnywhere)
        XCTAssertGreaterThanOrEqual(encountered.count, 18, "encountered: \(encountered)")

        var gaps: Set<Row> = []
        for level in levels {
            for entry in roster(level: level) where placedByLevel[level]?[entry.kind] == nil {
                gaps.insert(Row(level: level, kind: entry.kind))
            }
        }
        let measured = gaps.map { "L\($0.level) \($0.kind)" }.sorted()
        print("zero rows: \(measured)")
    }

    /// Level 1's roster holds its four original species and two that cannot hurt
    /// the player.
    func testLevelOneAddsOnlyHarmlessCreaturesToMain() {
        let originalSpecies: Set<Creature.Kind> = [.crawler, .scuttler, .bounder, .slimeskimmer]
        let harmlessAdditions: Set<Creature.Kind> = [.cowardmite, .healmender]
        for kind in harmlessAdditions {
            XCTAssertFalse(canDamagePlayer(kind), "\(kind)")
        }
        let added = Set(roster(level: 1).map(\.kind)).subtracting(originalSpecies)
        XCTAssertTrue(added.isSubset(of: harmlessAdditions), "added: \(added)")
    }

    /// Worlds of a quarter of the full size still place creatures at every level.
    func testSameSeedRunsMatchAtEveryLevel() throws {
        let width = 512, height = 256
        for level in levels {
            var first = try CaveRun(seed: DailyWorld.seed, width: width, height: height, level: level)
            var second = try CaveRun(seed: DailyWorld.seed, width: width, height: height, level: level)
            XCTAssertFalse(first.creatures.isEmpty, "level \(level)")
            for _ in 0..<30 {
                try first.advance(horizontal: 0, jump: false)
                try second.advance(horizontal: 0, jump: false)
            }
            XCTAssertEqual(first.sessionDigest, second.sessionDigest, "level \(level)")
        }
    }

    /// A bite, a shot or a suicide blast is how a species hurts the player.
    private func canDamagePlayer(_ kind: Creature.Kind) -> Bool {
        let spec = species(for: kind)
        return spec.biteHitPoints > 0 || spec.shotHitPoints > 0
            || (spec.attackMode == .suicideBlast && spec.explosionDamage > 0)
    }

    private func footprints(_ kinds: Set<Creature.Kind>) -> Set<String> {
        Set(kinds.map { "\(species(for: $0).width)x\(species(for: $0).height)" })
    }
}

/// Tests for creature spawning: determinism per seed, roster coverage, budget/cap.
@testable import SimulationCore
import XCTest

final class CreatureSpawnTests: XCTestCase {
    /// Deterministic spawns: same seed → identical spawns across two runs.
    func testSpawnsDeterministicPerSeed() throws {
        func spawnsFor(seed: Int) -> [CreatureSpawn] {
            let width = 256
            let height = 128
            let roster = CaveBiomeRoster.biomes[0].creatureRoster // level 1
            guard let layout = CaveSpawnTemplate.layout(width: width, height: height) else {
                XCTFail("Layout creation failed")
                return []
            }
            let materialAt: (Int, Int) -> Material = { _, _ in .empty }
            let isEmpty: (Int, Int) -> Bool = { _, _ in true }
            let termination = CaveSpawnTemplate.termination(layout: layout, isEmpty: isEmpty)
            let biomeBands: [CaveBiomeBand] = [
                CaveBiomeBand(name: "test deep", rowRange: -height / 2 ... height / 2)
            ]
            return generateCreatureSpawns(
                seed: UInt64(seed),
                width: width,
                height: height,
                layout: layout,
                termination: termination,
                materialAt: materialAt,
                roster: roster,
                biomeBands: biomeBands
            )
        }
        let first = spawnsFor(seed: 42)
        let second = spawnsFor(seed: 42)
        XCTAssertEqual(first.count, second.count, "Spawn count must be deterministic per seed")
        for (a, b) in zip(first, second) {
            XCTAssertEqual(a.position, b.position, "Spawn position must be deterministic per seed")
            XCTAssertEqual(a.kind, b.kind, "Spawn kind must be deterministic per seed")
        }
    }

    /// Every biome has a non-empty roster.
    func testEveryBiomeHasNonEmptyRoster() throws {
        let biomes = CaveBiomeRoster.biomes
        XCTAssertGreaterThan(biomes.count, 0, "No biomes registered")
        for (idx, biome) in biomes.enumerated() {
            let name = CaveBiomeRoster.biomeName(forLevel: idx + 1)
            XCTAssertFalse(biome.creatureRoster.isEmpty,
                           "Biome '\(name)' has an empty creature roster")
        }
    }

    /// Each new creature kind appears in at least one biome roster.
    func testEachNewKindInAtLeastOneRoster() throws {
        let biomes = CaveBiomeRoster.biomes
        let allKinds = Set(biomes.flatMap { $0.creatureRoster.map(\.kind) })
        for kind: Creature.Kind in [.emberwing, .slimeskimmer, .crystalstalker] {
            XCTAssertTrue(allKinds.contains(kind),
                          "\(kind) does not appear in any biome roster")
        }
    }

    /// Total spawns never exceed the entity cap (20) per biome run.
    func testSpawnCountRespectsEntityCap() throws {
        let biomes = CaveBiomeRoster.biomes
        for (idx, biome) in biomes.enumerated() {
            let name = CaveBiomeRoster.biomeName(forLevel: idx + 1)
            let biomeTotal = biome.creatureRoster.reduce(0) { $0 + $1.countBudget }
            XCTAssertLessThanOrEqual(biomeTotal, 20,
                                     "Biome '\(name)' budget \(biomeTotal) exceeds entity cap 20")
        }
    }

    /// Slimeskimmer spawns in at least one slime/water biome.
    func testSlimeskimmerSpawnsInLiquidBiome() throws {
        let biomes = CaveBiomeRoster.biomes
        var found = false
        for biome in biomes {
            for entry in biome.creatureRoster where entry.kind == .slimeskimmer {
                XCTAssertTrue(entry.spawnRules.contains("inSlime"),
                              "slimeskimmer roster entry missing inSlime rule")
                found = true
            }
        }
        XCTAssertTrue(found, "slimeskimmer must appear in at least one biome roster")
    }

    /// generateCreatureSpawns never returns more than min(totalBudget, 20).
    func testGenerateCreatureSpawnsRespectsCap() throws {
        let biome = CaveBiomeRoster.biomes[0] // level 1 = Mossy Surface
        let width = 256
        let height = 128
        let materialAt: (Int, Int) -> Material = { _, _ in .empty }
        let isEmpty: (Int, Int) -> Bool = { _, _ in true }
        guard let layout = CaveSpawnTemplate.layout(width: width, height: height) else {
            XCTFail("Layout creation failed")
            return
        }
        let termination = CaveSpawnTemplate.termination(layout: layout, isEmpty: isEmpty)
        let biomeBands: [CaveBiomeBand] = [
            CaveBiomeBand(name: "test deep", rowRange: -height / 2 ... height / 2)
        ]
        let spawns = generateCreatureSpawns(
            seed: UInt64(7),
            width: width,
            height: height,
            layout: layout,
            termination: termination,
            materialAt: materialAt,
            roster: biome.creatureRoster,
            biomeBands: biomeBands
        )
        let totalBudget = biome.creatureRoster.reduce(0) { $0 + $1.countBudget }
        XCTAssertLessThanOrEqual(spawns.count, min(totalBudget, 20),
                                 "Spawn count \(spawns.count) exceeds cap \(min(totalBudget, 20))")
    }

    /// Per-kind selection never exceeds that kind's effective budget.
    func testPerKindBudgetEnforced() throws {
        let biome = CaveBiomeRoster.biomes[0]
        let width = 256
        let height = 128
        let materialAt: (Int, Int) -> Material = { _, _ in .empty }
        let isEmpty: (Int, Int) -> Bool = { _, _ in true }
        guard let layout = CaveSpawnTemplate.layout(width: width, height: height) else {
            XCTFail("Layout creation failed")
            return
        }
        let termination = CaveSpawnTemplate.termination(layout: layout, isEmpty: isEmpty)
        let biomeBands: [CaveBiomeBand] = [
            CaveBiomeBand(name: "test deep", rowRange: -height / 2 ... height / 2)
        ]
        let roster = biome.creatureRoster
        // Single band covering everything → depthScaling ~ 1.0 for all entries,
        // so effective budget ≈ countBudget for each kind.
        let spawns = generateCreatureSpawns(
            seed: UInt64(7),
            width: width,
            height: height,
            layout: layout,
            termination: termination,
            materialAt: materialAt,
            roster: roster,
            biomeBands: biomeBands
        )
        var countsByKind: [Creature.Kind: Int] = [:]
        for spawn in spawns {
            countsByKind[spawn.kind, default: 0] += 1
        }
        for entry in roster {
            let selected = countsByKind[entry.kind] ?? 0
            XCTAssertLessThanOrEqual(selected, entry.countBudget,
                                     "Kind \(entry.kind) selected \(selected) times, " +
                                     "exceeds budget \(entry.countBudget)")
        }
    }

    /// Depth scaling reflects band depth: deeper bands yield fewer spawns
    /// for depthScaling-weighted kinds vs a single-surface band.
    func testDepthScalingReflectsBand() throws {
        let biome = CaveBiomeRoster.biomes[0]
        let width = 256
        let height = 128
        let materialAt: (Int, Int) -> Material = { _, _ in .empty }
        let isEmpty: (Int, Int) -> Bool = { _, _ in true }
        guard let layout = CaveSpawnTemplate.layout(width: width, height: height) else {
            XCTFail("Layout creation failed")
            return
        }
        let termination = CaveSpawnTemplate.termination(layout: layout, isEmpty: isEmpty)

        // Single surface band: full budget weight.
        let surfaceBand: [CaveBiomeBand] = [
            CaveBiomeBand(name: "surface", rowRange: 0 ... height / 2)
        ]
        let surfaceSpawns = generateCreatureSpawns(
            seed: UInt64(42), width: width, height: height, layout: layout,
            termination: termination, materialAt: materialAt,
            roster: biome.creatureRoster, biomeBands: surfaceBand
        )

        // Deep band: lower weight → fewer or equal spawns per depthScaling kind.
        let deepBand: [CaveBiomeBand] = [
            CaveBiomeBand(name: "deep", rowRange: -height / 2 ... -1)
        ]
        let deepSpawns = generateCreatureSpawns(
            seed: UInt64(42), width: width, height: height, layout: layout,
            termination: termination, materialAt: materialAt,
            roster: biome.creatureRoster, biomeBands: deepBand
        )

        // Surface band must not yield fewer spawns than deep band
        // (same seed, same roster; only band weights differ).
        XCTAssertGreaterThanOrEqual(surfaceSpawns.count, deepSpawns.count,
                                    "Surface band should yield >= deep band spawns")
    }

    /// Global entity cap (20) is never exceeded even when total budget is higher.
    func testGlobalCap() throws {
        // Sum of all budgets across all biomes > 20; cap must still hold per run.
        let biomes = CaveBiomeRoster.biomes
        for (idx, biome) in biomes.enumerated() {
            let name = CaveBiomeRoster.biomeName(forLevel: idx + 1)
            let width = 256
            let height = 128
            let materialAt: (Int, Int) -> Material = { _, _ in .empty }
            let isEmpty: (Int, Int) -> Bool = { _, _ in true }
            guard let layout = CaveSpawnTemplate.layout(width: width, height: height) else {
                XCTFail("Layout creation failed")
                return
            }
            let termination = CaveSpawnTemplate.termination(layout: layout, isEmpty: isEmpty)
            let biomeBands: [CaveBiomeBand] = [
                CaveBiomeBand(name: "\(name)", rowRange: -height / 2 ... height / 2)
            ]
            let spawns = generateCreatureSpawns(
                seed: UInt64(idx + 1),
                width: width,
                height: height,
                layout: layout,
                termination: termination,
                materialAt: materialAt,
                roster: biome.creatureRoster,
                biomeBands: biomeBands
            )
            XCTAssertLessThanOrEqual(spawns.count, 20,
                                     "Biome '\(name)' spawns \(spawns.count), exceeds cap 20")
        }
    }
}
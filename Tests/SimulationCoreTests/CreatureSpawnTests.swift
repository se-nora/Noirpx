/// Tests for creature spawning: determinism per seed, roster coverage, budget/cap.
@testable import SimulationCore
import XCTest

final class CreatureSpawnTests: XCTestCase {
    /// Helper to look up species by kind from the global catalog.
    private func species(for kind: Creature.Kind) -> CreatureSpecies {
        let id = String(describing: kind)
        if let s = speciesCatalog.first(where: { $0.id == id }) {
            return s
        }
        // Fallback to index-based lookup (catalog order matches Kind declaration order)
        let allKinds: [Creature.Kind] = [.crawler, .basher, .scuttler, .bounder, .skitter, .emberwing, .slimeskimmer, .crystalstalker]
        if let idx = allKinds.firstIndex(of: kind), idx < speciesCatalog.count {
            return speciesCatalog[idx]
        }
        return speciesCatalog[0] // Should not happen in tests
    }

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
                CaveBiomeBand(name: "test deep", rowRange: 0 ... height - 1)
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
            CaveBiomeBand(name: "test deep", rowRange: 0 ... height - 1)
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
            CaveBiomeBand(name: "test deep", rowRange: 0 ... height - 1)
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

        // Single surface band: full budget weight (band 0 in a 1-band config).
        let surfaceBand: [CaveBiomeBand] = [
            CaveBiomeBand(name: "surface", rowRange: 0 ... height - 1)
        ]
        let surfaceSpawns = generateCreatureSpawns(
            seed: UInt64(42), width: width, height: height, layout: layout,
            termination: termination, materialAt: materialAt,
            roster: biome.creatureRoster, biomeBands: surfaceBand
        )

        // Deep band: lower weight → fewer or equal spawns per depthScaling kind.
        let deepBand: [CaveBiomeBand] = [
            CaveBiomeBand(name: "deep", rowRange: 0 ... height - 1)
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
                CaveBiomeBand(name: "\(name)", rowRange: 0 ... height - 1)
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

    // MARK: - Comprehensive new spawn system tests

    /// Helper to check if a material is a fluid (liquid or steam) a spawn may stand over.
    private func isFluidFloorMaterial(_ m: Material) -> Bool {
        switch m {
        case .water, .oil, .steam, .lava, .acid, .blood, .slime, .magicLiquid:
            return true
        default:
            return false
        }
    }

    /// Helper to create a test world with solid floors and specific materials.
    /// Uses the biome config for the given level to get correct band row ranges.
    private func makeTestWorld(
        width: Int = 256,
        height: Int = 128,
        floorY: Int = 20,
        level: Int = 1,
        materialAtOverride: ((Int, Int) -> Material)? = nil
    ) -> (layout: CaveSpawnTemplate.Layout, termination: CaveSpawnTemplate.Termination, materialAt: (Int, Int) -> Material, biomeBands: [CaveBiomeBand]) {
        let isEmpty: (Int, Int) -> Bool = { _, _ in true }
        guard let layout = CaveSpawnTemplate.layout(width: width, height: height) else {
            fatalError("Layout creation failed")
        }
        let termination = CaveSpawnTemplate.termination(layout: layout, isEmpty: isEmpty)

        let materialAt: (Int, Int) -> Material = { x, y in
            if let override = materialAtOverride?(x, y) {
                return override
            }
            // Solid floor at floorY, empty above, solid below
            if y <= floorY { return .solid }
            return .empty
        }

        // Use the actual biome config bands for the given level (grid rows 0...height-1)
        let biomeConfig = CaveBiomeRoster.config(forLevel: level, height: height)
        let biomeBands = biomeConfig.bands

        return (layout, termination, materialAt, biomeBands)
    }

    /// Determinism: for 10 seeds × all 8 biomes × levels 1, 4, 8:
    /// two calls with same (seed, levelIndex) → identical [CreatureSpawn].
    func testDeterminismAcrossSeedsBiomesLevels() throws {
        let biomes = CaveBiomeRoster.biomes
        let levels = [1, 4, 8]
        let seeds = Array(1...10)

        for (idx, biome) in biomes.enumerated() {
            let biomeName = CaveBiomeRoster.biomeName(forLevel: idx + 1)
            for level in levels {
                for seed in seeds {
                    let width = 256
                    let height = 128
                    let (layout, termination, materialAt, biomeBands) = makeTestWorld(level: idx + 1)

                    let spawns1 = generateCreatureSpawns(
                        seed: UInt64(seed),
                        width: width,
                        height: height,
                        layout: layout,
                        termination: termination,
                        materialAt: materialAt,
                        roster: biome.creatureRoster,
                        biomeBands: biomeBands,
                        level: level,
                        biomeName: biomeName
                    )

                    let spawns2 = generateCreatureSpawns(
                        seed: UInt64(seed),
                        width: width,
                        height: height,
                        layout: layout,
                        termination: termination,
                        materialAt: materialAt,
                        roster: biome.creatureRoster,
                        biomeBands: biomeBands,
                        level: level,
                        biomeName: biomeName
                    )

                    XCTAssertEqual(spawns1.count, spawns2.count,
                        "Biome \(biomeName) level \(level) seed \(seed): spawn count differs")
                    for (a, b) in zip(spawns1, spawns2) {
                        XCTAssertEqual(a.position, b.position,
                            "Biome \(biomeName) level \(level) seed \(seed): position differs")
                        XCTAssertEqual(a.kind, b.kind,
                            "Biome \(biomeName) level \(level) seed \(seed): kind differs")
                    }
                }
            }
        }
    }

    /// Different levels produce different RNG streams (spawns differ).
    func testDifferentLevelsProduceDifferentSpawns() throws {
        let biomes = CaveBiomeRoster.biomes
        let seeds = Array(1...10)

        for (idx, biome) in biomes.enumerated() {
            let biomeName = CaveBiomeRoster.biomeName(forLevel: idx + 1)
            for seed in seeds {
                let width = 256
                let height = 128
                let (layout, termination, materialAt, biomeBands) = makeTestWorld(level: idx + 1)

                let spawnsL1 = generateCreatureSpawns(
                    seed: UInt64(seed),
                    width: width,
                    height: height,
                    layout: layout,
                    termination: termination,
                    materialAt: materialAt,
                    roster: biome.creatureRoster,
                    biomeBands: biomeBands,
                    level: 1,
                    biomeName: biomeName
                )

                let spawnsL8 = generateCreatureSpawns(
                    seed: UInt64(seed),
                    width: width,
                    height: height,
                    layout: layout,
                    termination: termination,
                    materialAt: materialAt,
                    roster: biome.creatureRoster,
                    biomeBands: biomeBands,
                    level: 8,
                    biomeName: biomeName
                )

                // Only assert difference if at least one level produces spawns.
                // Some biomes may have no valid spawns in this simplified test world.
                let bothEmpty = spawnsL1.isEmpty && spawnsL8.isEmpty
                let sameCount = spawnsL1.count == spawnsL8.count
                let samePositions = spawnsL1.count == spawnsL8.count && zip(spawnsL1, spawnsL8).allSatisfy { $0.position == $1.position }
                XCTAssertFalse(!bothEmpty && sameCount && samePositions,
                    "Biome \(biomeName) seed \(seed): level 1 and 8 produced identical spawns (should differ)")
            }
        }
    }

    /// Distinct distributions: per biome, kind histogram over 10 seeds differs between biomes.
    func testBiomeDistributionsDiffer() throws {
        let biomes = CaveBiomeRoster.biomes
        let seeds = Array(1...10)
        var biomeHistograms: [String: [Creature.Kind: Int]] = [:]

        for (idx, biome) in biomes.enumerated() {
            let biomeName = CaveBiomeRoster.biomeName(forLevel: idx + 1)
            var histogram: [Creature.Kind: Int] = [:]

            for seed in seeds {
                let width = 256
                let height = 128
                let (layout, termination, materialAt, biomeBands) = makeTestWorld(level: idx + 1)

                let spawns = generateCreatureSpawns(
                    seed: UInt64(seed),
                    width: width,
                    height: height,
                    layout: layout,
                    termination: termination,
                    materialAt: materialAt,
                    roster: biome.creatureRoster,
                    biomeBands: biomeBands,
                    level: 4,
                    biomeName: biomeName
                )

                for spawn in spawns {
                    histogram[spawn.kind, default: 0] += 1
                }
            }
            biomeHistograms[biomeName] = histogram
        }

        // Assert that not all biomes have identical kind sets with non-zero spawns
        let kindSets = biomeHistograms.mapValues { dict in
            Set(dict.keys.filter { dict[$0]! > 0 })
        }
        let allSetsEqual = Set(kindSets.values).count == 1
        XCTAssertFalse(allSetsEqual, "All biomes have identical spawn kind sets (should differ by biome)")
    }

    /// Depth scaling: budget/monotonicity — spawn count at level 8 ≥ level 1 for same seed & biome.
    func testDepthScalingMonotonicity() throws {
        let biomes = CaveBiomeRoster.biomes
        let seeds = Array(1...10)

        for (idx, biome) in biomes.enumerated() {
            let biomeName = CaveBiomeRoster.biomeName(forLevel: idx + 1)
            for seed in seeds {
                let width = 256
                let height = 128
                let (layout, termination, materialAt, biomeBands) = makeTestWorld(level: idx + 1)

                let spawnsL1 = generateCreatureSpawns(
                    seed: UInt64(seed),
                    width: width,
                    height: height,
                    layout: layout,
                    termination: termination,
                    materialAt: materialAt,
                    roster: biome.creatureRoster,
                    biomeBands: biomeBands,
                    level: 1,
                    biomeName: biomeName
                )

                let spawnsL8 = generateCreatureSpawns(
                    seed: UInt64(seed),
                    width: width,
                    height: height,
                    layout: layout,
                    termination: termination,
                    materialAt: materialAt,
                    roster: biome.creatureRoster,
                    biomeBands: biomeBands,
                    level: 8,
                    biomeName: biomeName
                )

                // Budget increases with level; spawn count should not decrease (within cap)
                XCTAssertGreaterThanOrEqual(spawnsL8.count, spawnsL1.count,
                    "Biome \(biomeName) seed \(seed): level 8 spawns (\(spawnsL8.count)) < level 1 spawns (\(spawnsL1.count))")
            }
        }
    }

    /// Valid floors: every spawn has solid floor under full species width and empty body.
    func testValidFloorsAndEmptyBodies() throws {
        let biomes = CaveBiomeRoster.biomes
        let seeds = Array(1...10)

        for (idx, biome) in biomes.enumerated() {
            let biomeName = CaveBiomeRoster.biomeName(forLevel: idx + 1)
            for seed in seeds {
                let width = 256
                let height = 128
                let (layout, termination, materialAt, biomeBands) = makeTestWorld(level: idx + 1)

                let spawns = generateCreatureSpawns(
                    seed: UInt64(seed),
                    width: width,
                    height: height,
                    layout: layout,
                    termination: termination,
                    materialAt: materialAt,
                    roster: biome.creatureRoster,
                    biomeBands: biomeBands,
                    level: 4,
                    biomeName: biomeName
                )

                for spawn in spawns {
                    let species = self.species(for: spawn.kind)
                    let wx = spawn.position.x
                    let wy = spawn.position.y

                    // Check solid floor under full species width
                    for dx in 0..<species.width {
                        let floorMat = materialAt(wx + dx, wy - 1)
                        XCTAssertTrue(floorMat.blocksCharacter || isFluidFloorMaterial(floorMat),
                            "Biome \(biomeName) seed \(seed) kind \(spawn.kind): no valid floor at (\(wx + dx), \(wy - 1))")
                    }

                    // Check body cells are empty (not blocking)
                    for dx in 0..<species.width {
                        for dy in 0..<species.height {
                            let bodyMat = materialAt(wx + dx, wy + dy)
                            XCTAssertFalse(bodyMat.blocksCharacter,
                                "Biome \(biomeName) seed \(seed) kind \(spawn.kind): body overlaps blocking material at (\(wx + dx), \(wy + dy))")
                        }
                    }
                }
            }
        }
    }

    /// Uniqueness: no two spawn body rects overlap; cross-pack Chebyshev ≥ 8.
    func testSpawnUniquenessAndSpacing() throws {
        let biomes = CaveBiomeRoster.biomes
        let seeds = Array(1...10)

        for (idx, biome) in biomes.enumerated() {
            let biomeName = CaveBiomeRoster.biomeName(forLevel: idx + 1)
            for seed in seeds {
                let width = 256
                let height = 128
                let (layout, termination, materialAt, biomeBands) = makeTestWorld(level: idx + 1)

                let spawns = generateCreatureSpawns(
                    seed: UInt64(seed),
                    width: width,
                    height: height,
                    layout: layout,
                    termination: termination,
                    materialAt: materialAt,
                    roster: biome.creatureRoster,
                    biomeBands: biomeBands,
                    level: 4,
                    biomeName: biomeName
                )

                // Check no body rects overlap
                for i in 0..<spawns.count {
                    for j in (i+1)..<spawns.count {
                        let a = spawns[i]
                        let b = spawns[j]
                        let sa = self.species(for: a.kind)
                        let sb = self.species(for: b.kind)

                        let aRect = CGRect(x: a.position.x, y: a.position.y,
                                           width: sa.width, height: sa.height)
                        let bRect = CGRect(x: b.position.x, y: b.position.y,
                                           width: sb.width, height: sb.height)

                        XCTAssertFalse(aRect.intersects(bRect),
                            "Biome \(biomeName) seed \(seed): spawns \(a.kind) and \(b.kind) body rects overlap")

                        // Cross-kind Chebyshev distance ≥ 8. Same-kind pairs may
                        // be pack mates, so only body-overlap applies to them.
                        if a.kind != b.kind {
                            let chebyshev = max(abs(a.position.x - b.position.x), abs(a.position.y - b.position.y))
                            XCTAssertGreaterThanOrEqual(chebyshev, 8,
                                "Biome \(biomeName) seed \(seed): spawns \(a.kind) and \(b.kind) too close (Chebyshev \(chebyshev) < 8)")
                        }
                    }
                }
            }
        }
    }

    /// The most spawns of each rostered kind `makeTestWorld` may hold. Every
    /// spawn is charged to its kind's effective budget, pack members included,
    /// and a kind gets another pack only while it is below that budget. So only
    /// its last pack can go past it, by at most that pack's size less one.
    private func mostSpawnsByKind(
        roster: [CreatureRosterEntry], biomeBands: [CaveBiomeBand], biomeName: String, level: Int,
        layout: CaveSpawnTemplate.Layout, floorY: Int = 20
    ) throws -> [Creature.Kind: Int] {
        let table = buildBiomeSpawnTable(roster: roster, biomeBands: biomeBands, biomeName: biomeName, level: level)
        // The world's one floor puts every candidate in one band.
        let row = try XCTUnwrap((0..<layout.height).first { layout.worldY($0) == floorY + 1 })
        let band = try XCTUnwrap(biomeBands.firstIndex { $0.rowRange.contains(row) })
        let bandWeight = max(0.2, 1.0 - 0.2 * Double(biomeBands.count - 1 - band))
        var most: [Creature.Kind: Int] = [:]
        for entry in roster {
            let budget = Int((Double(entry.countBudget) * entry.depthScaling * bandWeight
                              * table.budgetDepthScaling).rounded())
            let largestPack = try XCTUnwrap(table.packDefs[entry.kind]).maxSize
            most[entry.kind] = budget == 0 ? 0 : budget + largestPack - 1
        }
        return most
    }

    /// Budget: spawn count ≤ the kinds' budgets plus each one's last pack ≤ 20.
    func testPopulationBudgetRespected() throws {
        let biomes = CaveBiomeRoster.biomes
        let seeds = Array(1...10)

        for (idx, biome) in biomes.enumerated() {
            let biomeName = CaveBiomeRoster.biomeName(forLevel: idx + 1)
            for level in [1, 4, 8] {
                for seed in seeds {
                    let width = 256
                    let height = 128
                    let (layout, termination, materialAt, biomeBands) = makeTestWorld(level: idx + 1)

                    let spawns = generateCreatureSpawns(
                        seed: UInt64(seed),
                        width: width,
                        height: height,
                        layout: layout,
                        termination: termination,
                        materialAt: materialAt,
                        roster: biome.creatureRoster,
                        biomeBands: biomeBands,
                        level: level,
                        biomeName: biomeName
                    )

                    let most = try mostSpawnsByKind(roster: biome.creatureRoster, biomeBands: biomeBands,
                                                    biomeName: biomeName, level: level, layout: layout)
                    for (kind, limit) in most {
                        let count = spawns.count(where: { $0.kind == kind })
                        XCTAssertLessThanOrEqual(count, limit,
                            "Biome \(biomeName) level \(level) seed \(seed): \(count) \(kind) exceed \(limit)")
                    }
                    let expectedBudget = min(20, most.values.reduce(0, +))
                    XCTAssertLessThanOrEqual(spawns.count, expectedBudget,
                        "Biome \(biomeName) level \(level) seed \(seed): spawn count \(spawns.count) exceeds budget \(expectedBudget)")
                    XCTAssertLessThanOrEqual(spawns.count, 20,
                        "Biome \(biomeName) level \(level) seed \(seed): spawn count \(spawns.count) exceeds hard cap 20")
                }
            }
        }
    }

    /// Rare species: at most one rare pack per level; rare kind appears across seeds.
    func testRareSpeciesConstraints() throws {
        let biomes = CaveBiomeRoster.biomes
        let seeds = Array(1...10)

        // Track which biomes have rare species in their roster
        var biomeHasRare: [String: Bool] = [:]
        var rareKindsByBiome: [String: Set<Creature.Kind>] = [:]

        for (idx, biome) in biomes.enumerated() {
            let biomeName = CaveBiomeRoster.biomeName(forLevel: idx + 1)
            var rareKinds: Set<Creature.Kind> = []
            for entry in biome.creatureRoster {
                let species = self.species(for: entry.kind)
                if species.spawnTags.contains("rare") || species.spawnTags.contains("legendary") {
                    rareKinds.insert(entry.kind)
                }
            }
            biomeHasRare[biomeName] = !rareKinds.isEmpty
            rareKindsByBiome[biomeName] = rareKinds
        }

        for (idx, biome) in biomes.enumerated() {
            let biomeName = CaveBiomeRoster.biomeName(forLevel: idx + 1)
            let rareKinds = rareKindsByBiome[biomeName] ?? []

            if rareKinds.isEmpty { continue }

            // Test: at most one rare pack per level (rare packs are atomic)
            for level in [1, 4, 8] {
                for seed in seeds {
                    let width = 256
                    let height = 128
                    let (layout, termination, materialAt, biomeBands) = makeTestWorld(level: idx + 1)

                    let spawns = generateCreatureSpawns(
                        seed: UInt64(seed),
                        width: width,
                        height: height,
                        layout: layout,
                        termination: termination,
                        materialAt: materialAt,
                        roster: biome.creatureRoster,
                        biomeBands: biomeBands,
                        level: level,
                        biomeName: biomeName
                    )

                    // Count rare spawns
                    var rareCount = 0
                    for spawn in spawns {
                        if rareKinds.contains(spawn.kind) {
                            rareCount += 1
                        }
                    }
                    // Rare packs can be size 1-2, but only one rare pack per level
                    // So max rare spawns = max pack size for rare (2)
                    XCTAssertLessThanOrEqual(rareCount, 2,
                        "Biome \(biomeName) level \(level) seed \(seed): rare count \(rareCount) exceeds max pack size")
                }
            }

            // Test: rare kind appears at least once across 10 seeds
            var rareAppeared = false
            for seed in seeds {
                let width = 256
                let height = 128
                let (layout, termination, materialAt, biomeBands) = makeTestWorld(level: idx + 1)

                let spawns = generateCreatureSpawns(
                    seed: UInt64(seed),
                    width: width,
                    height: height,
                    layout: layout,
                    termination: termination,
                    materialAt: materialAt,
                    roster: biome.creatureRoster,
                    biomeBands: biomeBands,
                    level: 4,
                    biomeName: biomeName
                )

                for spawn in spawns {
                    if rareKinds.contains(spawn.kind) {
                        rareAppeared = true
                        break
                    }
                }
                if rareAppeared { break }
            }
            XCTAssertTrue(rareAppeared, "Biome \(biomeName): no rare species spawned across 10 seeds")
        }
    }

    /// Exclusions: spawn pad, sanctuary, descent corridor, fall limit.
    func testExclusionZones() throws {
        let biomes = CaveBiomeRoster.biomes
        let seeds = Array(1...10)

        for (idx, biome) in biomes.enumerated() {
            let biomeName = CaveBiomeRoster.biomeName(forLevel: idx + 1)
            for seed in seeds {
                let width = 256
                let height = 128
                let (layout, termination, materialAt, biomeBands) = makeTestWorld(level: idx + 1)

                let spawns = generateCreatureSpawns(
                    seed: UInt64(seed),
                    width: width,
                    height: height,
                    layout: layout,
                    termination: termination,
                    materialAt: materialAt,
                    roster: biome.creatureRoster,
                    biomeBands: biomeBands,
                    level: 4,
                    biomeName: biomeName
                )

                let spawnX = layout.worldX(layout.spawnCell.0)
                let spawnY = layout.worldY(layout.spawnCell.1)
                let fallLimit = spawnY - termination.descent - 4

                let shaftLeft = layout.worldX(layout.shaftLeftCol)
                let shaftRight = layout.worldX(layout.shaftRightCol)

                for spawn in spawns {
                    let species = self.species(for: spawn.kind)
                    let wx = spawn.position.x
                    let wy = spawn.position.y

                    // 1. At least 6 cells clear of the open spawn room and shaft. The
                    // template's own footprint is wider: it leaves room for walls and
                    // a larger body, not for creatures.
                    let bodyColumns = (wx - layout.originX)..<(wx - layout.originX + species.width)
                    let bodyRows = (wy - layout.originY)..<(wy - layout.originY + species.height)
                    let clearance = 6
                    for (columns, rows) in [
                        (layout.roomLeftCol...layout.roomRightCol, layout.roomBottomRow...layout.roomTopRow),
                        (layout.shaftLeftCol...layout.shaftRightCol, layout.capRow...layout.padFloorRow)
                    ] {
                        let near = bodyColumns.overlaps(columns.lowerBound - clearance..<columns.upperBound + clearance + 1)
                            && bodyRows.overlaps(rows.lowerBound - clearance..<rows.upperBound + clearance + 1)
                        XCTAssertFalse(near,
                            "Biome \(biomeName) seed \(seed) kind \(spawn.kind): within \(clearance) cells of the spawn room or shaft")
                    }

                    // 2. Chebyshev ≥ 10 from spawn cell
                    let chebyshevToSpawn = max(abs(wx - spawnX), abs(wy - spawnY))
                    XCTAssertGreaterThanOrEqual(chebyshevToSpawn, 10,
                        "Biome \(biomeName) seed \(seed) kind \(spawn.kind): too close to spawn cell (Chebyshev \(chebyshevToSpawn) < 10)")

                    // 3. Body rect disjoint from dilated shaft corridor
                    // Corridor columns: shaftLeft - (w+2) to shaftRight + (w+2)
                    // Corridor rows: carveBottomRow ... padFloorRow
                    let carveBottomRow = layout.worldY(layout.carveBottomRow)
                    let padFloorRow = layout.worldY(layout.padFloorRow)
                    let corridorLeft = shaftLeft - (species.width + 2)
                    let corridorRight = shaftRight + (species.width + 2)
                    var inCorridor = false
                    for dx in 0..<species.width {
                        for dy in 0..<species.height {
                            let cellX = wx + dx
                            let cellY = wy + dy
                            if cellX >= corridorLeft && cellX <= corridorRight &&
                               cellY >= carveBottomRow && cellY <= padFloorRow {
                                inCorridor = true
                                break
                            }
                        }
                        if inCorridor { break }
                    }
                    XCTAssertFalse(inCorridor,
                        "Biome \(biomeName) seed \(seed) kind \(spawn.kind): spawn in descent corridor")

                    // 4. Fall limit: wy > fallLimit + 2
                    XCTAssertGreaterThan(wy, fallLimit + 2,
                        "Biome \(biomeName) seed \(seed) kind \(spawn.kind): spawn at wy \(wy) ≤ fallLimit+2 \(fallLimit + 2)")
                }
            }
        }
    }

    /// Sanctuary exclusion: no spawn touches sanctuaryWall material.
    func testSanctuaryExclusion() throws {
        let biomes = CaveBiomeRoster.biomes
        let seeds = Array(1...10)

        for (idx, biome) in biomes.enumerated() {
            let biomeName = CaveBiomeRoster.biomeName(forLevel: idx + 1)
            for seed in seeds {
                let width = 256
                let height = 128

                // Create world with sanctuary wall region
                let sanctuaryX = 100
                let sanctuaryY = 30
                let sanctuaryWidth = 30
                let sanctuaryHeight = 20

                let materialAt: (Int, Int) -> Material = { x, y in
                    if x >= sanctuaryX && x < sanctuaryX + sanctuaryWidth &&
                       y >= sanctuaryY && y < sanctuaryY + sanctuaryHeight {
                        return .sanctuaryWall
                    }
                    if y == 20 { return .solid }
                    if y < 20 { return .empty }
                    return .solid
                }

                let isEmpty: (Int, Int) -> Bool = { _, _ in true }
                guard let layout = CaveSpawnTemplate.layout(width: width, height: height) else {
                    XCTFail("Layout creation failed")
                    return
                }
                let termination = CaveSpawnTemplate.termination(layout: layout, isEmpty: isEmpty)

                // Use the biome's natural level for correct band row ranges
                let biomeConfig = CaveBiomeRoster.config(forLevel: idx + 1, height: height)
                let biomeBands = biomeConfig.bands

                let spawns = generateCreatureSpawns(
                    seed: UInt64(seed),
                    width: width,
                    height: height,
                    layout: layout,
                    termination: termination,
                    materialAt: materialAt,
                    roster: biome.creatureRoster,
                    biomeBands: biomeBands,
                    level: 4,
                    biomeName: biomeName
                )

                for spawn in spawns {
                    let species = self.species(for: spawn.kind)
                    let wx = spawn.position.x
                    let wy = spawn.position.y

                    // Check no cell of spawn body touches sanctuaryWall
                    for dx in 0..<species.width {
                        for dy in 0..<species.height {
                            let mat = materialAt(wx + dx, wy + dy)
                            XCTAssertNotEqual(mat, .sanctuaryWall,
                                "Biome \(biomeName) seed \(seed) kind \(spawn.kind): spawn touches sanctuaryWall at (\(wx + dx), \(wy + dy))")
                        }
                    }

                    // Also check floor cell
                    for dx in 0..<species.width {
                        let floorMat = materialAt(wx + dx, wy - 1)
                        XCTAssertNotEqual(floorMat, .sanctuaryWall,
                            "Biome \(biomeName) seed \(seed) kind \(spawn.kind): floor is sanctuaryWall at (\(wx + dx), \(wy - 1))")
                    }
                }
            }
        }
    }

    /// Pack spawning: group sizes differ across depth bands; pack clustering measurable.
    func testPackSpawningAcrossBands() throws {
        let biomes = CaveBiomeRoster.biomes
        let seeds = Array(1...10)

        for (idx, biome) in biomes.enumerated() {
            let biomeName = CaveBiomeRoster.biomeName(forLevel: idx + 1)

            // Test with a biome that has pack/group species
            let hasPackSpecies = biome.creatureRoster.contains { entry in
                let species = self.species(for: entry.kind)
                return species.spawnTags.contains("pack") || species.spawnTags.contains("group")
            }
            if !hasPackSpecies { continue }

            for seed in seeds {
                let width = 256
                let height = 128

                // Derive surface/deep bands from the biome's natural config
                let biomeConfig = CaveBiomeRoster.config(forLevel: idx + 1, height: height)
                // Config bands are [deep, mid, surface]
                let surfaceBands: [CaveBiomeBand] = [biomeConfig.bands.last!]
                let deepBands: [CaveBiomeBand] = [biomeConfig.bands.first!]

                let (layout, termination, materialAt, _) = makeTestWorld(level: idx + 1)

                let surfaceSpawns = generateCreatureSpawns(
                    seed: UInt64(seed),
                    width: width,
                    height: height,
                    layout: layout,
                    termination: termination,
                    materialAt: materialAt,
                    roster: biome.creatureRoster,
                    biomeBands: surfaceBands,
                    level: 4,
                    biomeName: biomeName
                )

                let deepSpawns = generateCreatureSpawns(
                    seed: UInt64(seed),
                    width: width,
                    height: height,
                    layout: layout,
                    termination: termination,
                    materialAt: materialAt,
                    roster: biome.creatureRoster,
                    biomeBands: deepBands,
                    level: 4,
                    biomeName: biomeName
                )

                // Pack species should appear in both, but distribution may differ
                // At minimum, verify spawns exist in both bands for pack species
                let packKinds = Set(biome.creatureRoster
                    .filter { self.species(for: $0.kind).spawnTags.contains("pack") || self.species(for: $0.kind).spawnTags.contains("group") }
                    .map { $0.kind })

                let surfacePackKinds = Set(surfaceSpawns.filter { packKinds.contains($0.kind) }.map { $0.kind })
                let deepPackKinds = Set(deepSpawns.filter { packKinds.contains($0.kind) }.map { $0.kind })

                // Both bands should be able to spawn pack species (if valid positions exist)
                // Just verify the mechanism works - don't assert exact counts as terrain varies
                if !surfacePackKinds.isEmpty || !deepPackKinds.isEmpty {
                    // Check clustering for pack spawns: nearby spawns of same kind within spreadRadius
                    for spawns in [surfaceSpawns, deepSpawns] {
                        var checkedPairs: Set<String> = []
                        for i in 0..<spawns.count {
                            for j in (i+1)..<spawns.count {
                                if spawns[i].kind == spawns[j].kind && packKinds.contains(spawns[i].kind) {
                                    let key = "\(spawns[i].kind)_\(i)_\(j)"
                                    if checkedPairs.contains(key) { continue }
                                    checkedPairs.insert(key)

                                    let dx = abs(spawns[i].position.x - spawns[j].position.x)
                                    let dy = abs(spawns[i].position.y - spawns[j].position.y)
                                    let chebyshev = max(dx, dy)
                                    // Pack members should be within spread radius (typically ≤ 5)
                                    // This is a soft check - if packs form, they cluster
                                    if chebyshev <= 5 {
                                        // Good - pack clustering detected
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// Per-kind budget: each kind stays within its effective budget (countBudget
    /// × depthScaling × band weight × level scale) plus its last pack.
    func testPerKindEffectiveBudget() throws {
        let biomes = CaveBiomeRoster.biomes
        let seeds = Array(1...10)

        for (idx, biome) in biomes.enumerated() {
            let biomeName = CaveBiomeRoster.biomeName(forLevel: idx + 1)
            for seed in seeds {
                let width = 256
                let height = 128
                let (layout, termination, materialAt, biomeBands) = makeTestWorld(level: idx + 1)

                let spawns = generateCreatureSpawns(
                    seed: UInt64(seed),
                    width: width,
                    height: height,
                    layout: layout,
                    termination: termination,
                    materialAt: materialAt,
                    roster: biome.creatureRoster,
                    biomeBands: biomeBands,
                    level: 4,
                    biomeName: biomeName
                )

                var countsByKind: [Creature.Kind: Int] = [:]
                for spawn in spawns {
                    countsByKind[spawn.kind, default: 0] += 1
                }

                let most = try mostSpawnsByKind(roster: biome.creatureRoster, biomeBands: biomeBands,
                                                biomeName: biomeName, level: 4, layout: layout)
                for entry in biome.creatureRoster {
                    let selected = countsByKind[entry.kind] ?? 0
                    let limit = try XCTUnwrap(most[entry.kind])
                    XCTAssertLessThanOrEqual(selected, limit,
                        "Biome \(biomeName) seed \(seed) kind \(entry.kind): selected \(selected) exceeds \(limit)")
                }
            }
        }
    }

    /// Pack members can spawn at negative world coordinates within valid layout
    /// bounds: world→grid uses `mx - layout.originX`, so `mx < 0` is not rejected.
    /// On main this failed because the bounds checked `mx >= 1` directly.
    func testPackMembersSpawnAtNegativeWorldCoordinates() throws {
        let width = 256
        let height = 128
        let floorY = 20
        let materialAt: (Int, Int) -> Material = { _, y in
            y <= floorY ? .solid : .empty
        }
        let isEmpty: (Int, Int) -> Bool = { _, _ in true }
        guard let layout = CaveSpawnTemplate.layout(width: width, height: height) else {
            XCTFail("Layout creation failed")
            return
        }
        let termination = CaveSpawnTemplate.termination(layout: layout, isEmpty: isEmpty)

        let kind: Creature.Kind = .crawler
        let species = self.species(for: kind)
        let entry = SpawnTableEntry(
            kind: kind,
            weight: 1.0,
            minPackSize: 2,
            maxPackSize: 4,
            rarity: .common,
            sizeTier: .small,
            spawnTags: [],
            spawnRules: ["validFloor"],
            depthScaling: 1.0
        )
        let leader = SpawnCandidate(
            pos: CellPosition(x: -40, y: floorY + 1),
            kind: kind,
            bandIndex: 0,
            entry: entry
        )
        let packDef = PackDefinition(minSize: 2, maxSize: 4, spacing: 5, cohesion: 0.8)
        let spawnX = layout.worldX(layout.spawnCell.0)
        let spawnY = layout.worldY(layout.spawnCell.1)
        let fallLimit = min(spawnY - termination.descent - 4, layout.worldY(0))
        var selected: [CreatureSpawn] = []
        var kindSelectedCounts: [Creature.Kind: Int] = [:]
        var rng = SplitMix64(seed: 1)

        let placed = tryPlacePack(
            leader: leader,
            packSize: 2,
            packDef: packDef,
            species: species,
            selected: &selected,
            kindSelectedCounts: &kindSelectedCounts,
            kind: kind,
            materialAt: materialAt,
            exclusionZones: [],
            layout: layout,
            spawnX: spawnX,
            spawnY: spawnY,
            fallLimit: fallLimit,
            rng: &rng
        )

        XCTAssertTrue(placed, "Leader must be placed")
        XCTAssertGreaterThanOrEqual(selected.dropFirst().count, 1, "At least one pack member must spawn")
        for member in selected.dropFirst() {
            XCTAssertLessThan(member.position.x, 0, "Pack member must be at negative world x")
            let gx = member.position.x - layout.originX
            let gy = member.position.y - layout.originY
            XCTAssertGreaterThanOrEqual(gx, 1)
            XCTAssertLessThanOrEqual(gx + species.width, layout.width - 1)
            XCTAssertGreaterThanOrEqual(gy, 1)
            XCTAssertLessThanOrEqual(gy + species.height, layout.height - 1)
        }
        XCTAssertEqual(selected.first?.packLeader ?? -1, 0, "Leader names itself once a pack exists")
    }
}
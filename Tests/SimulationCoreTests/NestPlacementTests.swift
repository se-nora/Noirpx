@testable import SimulationCore
import WorldTestSupport
import XCTest

final class NestPlacementTests: XCTestCase {
    /// Everything `generateNestSpawns` takes besides the seed.
    private struct Input {
        let layout: CaveSpawnTemplate.Layout
        let termination: CaveSpawnTemplate.Termination
        let materialAt: (Int, Int) -> Material
        let roster: [CreatureRosterEntry]
        var bands: [CaveBiomeBand]
        var creatureSpawns: [CreatureSpawn]
        let level: Int
        var biomeName: String

        func nests(seed: UInt64) -> [NestSpawn] {
            generateNestSpawns(
                seed: seed, width: layout.width, height: layout.height, layout: layout,
                termination: termination, materialAt: materialAt, roster: roster, biomeBands: bands,
                creatureSpawns: creatureSpawns, level: level, biomeName: biomeName
            )
        }
    }

    /// A solid world with carved pockets, addressed by grid cell (y up).
    private struct Synthetic {
        let layout: CaveSpawnTemplate.Layout
        var cells: [Material]

        init(width: Int = 256, height: Int = 128) throws {
            layout = try XCTUnwrap(CaveSpawnTemplate.layout(width: width, height: height))
            XCTAssertTrue(Material.solid.blocksCharacter)
            cells = [Material](repeating: .solid, count: width * height)
        }

        subscript(gx: Int, gy: Int) -> Material {
            get { cells[gy * layout.width + gx] }
            set { cells[gy * layout.width + gx] = newValue }
        }

        /// Empties the square whose minimum corner is `(gx, gy)`.
        mutating func carve(_ gx: Int, _ gy: Int, side: Int = 3) {
            for row in gy..<gy + side {
                for column in gx..<gx + side { self[column, row] = .empty }
            }
        }

        /// Solid up to `floorRow`, open above it.
        mutating func openAbove(floorRow: Int) {
            for row in (floorRow + 1)..<layout.height {
                for column in 0..<layout.width { self[column, row] = .empty }
            }
        }

        func input(level: Int = 1, descent: Int = 32) -> Input {
            let layout = layout
            let cells = cells
            let config = CaveBiomeRoster.config(forLevel: level, height: layout.height)
            return Input(
                layout: layout,
                termination: CaveSpawnTemplate.Termination(
                    kind: .cap, carveBottomRow: layout.capRow, wallBottomRow: layout.capRow - 1, descent: descent),
                materialAt: { x, y in
                    let gx = x - layout.originX
                    let gy = y - layout.originY
                    guard (0..<layout.width).contains(gx), (0..<layout.height).contains(gy) else { return .solid }
                    return cells[gy * layout.width + gx]
                },
                roster: config.creatureRoster,
                bands: config.bands,
                creatureSpawns: [],
                level: level,
                biomeName: CaveBiomeRoster.biomeName(forLevel: level)
            )
        }
    }

    /// The inputs a Cave Run would give the generator before its first tick.
    private func realInput(seed: UInt64, width: Int, height: Int, level: Int) throws -> Input {
        let run = try CaveRun(seed: seed, width: width, height: height, level: level)
        let world = run.world
        let layout = try XCTUnwrap(CaveSpawnTemplate.layout(width: width, height: height))
        let materialAt: (Int, Int) -> Material = { x, y in world.material(at: CellPosition(x: x, y: y)) }
        let termination = CaveSpawnTemplate.termination(layout: layout) { gx, gy in
            materialAt(layout.worldX(gx), layout.worldY(gy)) == .empty
        }
        // The scan of the finished world may differ from the generator's own
        // descent; it cannot matter while the fall limit is grid row 0, the bottom.
        XCTAssertGreaterThanOrEqual(
            layout.worldY(layout.spawnCell.1) - CaveSpawnTemplate.maxShaftDepth - 4, layout.worldY(0))
        let config = CaveBiomeRoster.config(forLevel: level, height: height)
        return Input(
            layout: layout,
            termination: termination,
            materialAt: materialAt,
            roster: config.creatureRoster,
            bands: config.bands,
            creatureSpawns: run.creatures.map { CreatureSpawn(position: $0.position, kind: $0.kind) },
            level: level,
            biomeName: CaveBiomeRoster.biomeName(forLevel: level)
        )
    }

    /// The placement rules restated from the goal, cell by cell. Calls no
    /// `NestPlacement` code.
    private func violations(of nests: [NestSpawn], in input: Input) -> [String] {
        var found: [String] = []
        if nests.count > 5 { found.append("more than 5 nests") }
        let layout = input.layout
        let spawn = (x: layout.worldX(layout.spawnCell.0), y: layout.worldY(layout.spawnCell.1))
        let fallLimit = min(spawn.y - input.termination.descent - 4, layout.worldY(0))
        let shaftLeft = layout.worldX(layout.shaftLeftCol)
        let shaftRight = layout.worldX(layout.shaftRightCol)

        for (number, nest) in nests.enumerated() {
            let size = nest.nestKind.size
            let origin = nest.position
            func fail(_ rule: String) { found.append("nest \(number) at \(origin.x),\(origin.y): \(rule)") }

            let gridX = origin.x - layout.originX
            let gridY = origin.y - layout.originY
            if gridX < 1 || gridX + size.x - 1 > layout.width - 2 { fail("bounds x") }
            if gridY < 1 || gridY + size.y - 1 > layout.height - 2 { fail("bounds y") }
            if !input.bands.contains(where: { $0.rowRange.contains(gridY) }) { fail("bottom row outside bands") }
            if origin.y <= fallLimit + 2 { fail("fall limit") }

            for x in origin.x..<origin.x + size.x {
                if x >= shaftLeft - size.x - 2 && x <= shaftRight + size.x + 2 { fail("corridor") }
                let floor = input.materialAt(x, origin.y - 1)
                if !floor.blocksCharacter { fail("floor missing") }
                if floor == .sanctuaryWall { fail("sanctuary floor") }
                for y in origin.y..<origin.y + size.y {
                    let material = input.materialAt(x, y)
                    if material != .empty { fail("body not empty") }
                    if material == .sanctuaryWall { fail("sanctuary body") }
                    if max(abs(x - spawn.x), abs(y - spawn.y)) < 15 { fail("near spawn") }
                    for creature in input.creatureSpawns {
                        let body = species(for: creature.kind)
                        if x >= creature.position.x && x < creature.position.x + body.width
                            && y >= creature.position.y && y < creature.position.y + body.height {
                            fail("overlaps creature")
                        }
                    }
                }
            }

            for (other, earlier) in nests.prefix(number).enumerated() {
                let dx = abs((origin.x + size.x / 2) - (earlier.position.x + earlier.nestKind.size.x / 2))
                let dy = abs((origin.y + size.y / 2) - (earlier.position.y + earlier.nestKind.size.y / 2))
                if max(dx, dy) < 12 { fail("within 12 of nest \(other)") }
            }

            guard let config = NestBiomeConfig.kinds(forLevel: input.level).first(where: { $0.nestKind == nest.nestKind })
            else {
                fail("kind not configured")
                continue
            }
            if !config.spawnIntervalTicks.contains(nest.spawnIntervalTicks)
                || !(300...900).contains(nest.spawnIntervalTicks) { fail("interval") }
            if !config.maxAliveCreatures.contains(nest.maxAliveCreatures)
                || !(2...4).contains(nest.maxAliveCreatures) { fail("cap") }
            if nest.rosterIndices.isEmpty || nest.rosterIndices != Set(nest.rosterIndices).sorted() {
                fail("roster indices empty, unsorted or repeated")
            }
            for index in nest.rosterIndices {
                guard input.roster.indices.contains(index) else {
                    fail("roster index \(index) out of range")
                    continue
                }
                let entry = input.roster[index]
                if !config.creatureKinds.contains(entry.kind) { fail("\(entry.kind) not configured") }
                if !Set(entry.spawnRules).isSubset(of: ["validFloor", "air"]) { fail("\(entry.kind) not eligible") }
            }
        }
        return found
    }

    private func assertKinds(_ histograms: [Int: [SpawnerNest.NestKind: Int]]) {
        for level in 1...8 {
            let configured = Set(NestBiomeConfig.kinds(forLevel: level).map(\.nestKind))
            let observed = Set(histograms[level, default: [:]].keys)
            XCTAssertEqual(observed, configured, "level \(level)")
        }
        XCTAssertGreaterThan(Set(histograms.values).count, 1, "every biome has the same histogram")
    }

    /// Prints an evidence figure and appends it to the file named by
    /// NOIRPX_NEST_EVIDENCE, since the test runner only shows failing output.
    private func report(_ line: String) {
        print(line)
        guard let path = ProcessInfo.processInfo.environment["NOIRPX_NEST_EVIDENCE"] else { return }
        guard let file = fopen(path, "a") else {
            XCTFail("cannot append to \(path)")
            return
        }
        fputs(line + "\n", file)
        fclose(file)
    }

    private func reportCallTime(_ label: String, _ input: Input) {
        var nests: [NestSpawn] = []
        let elapsed = ContinuousClock().measure { nests = input.nests(seed: 1) }
        report("nest call time, \(label), \(input.layout.width)x\(input.layout.height): \(elapsed), \(nests.count) nests")
    }

    // MARK: - Real worlds

    func testFullMatrixOneToFiveValidNests() throws {
        try skipUnlessSlowTier()
        var histograms: [Int: [SpawnerNest.NestKind: Int]] = [:]
        for level in 1...8 {
            var counts: [Int] = []
            for seed in DailyWorld.seeds {
                let input = try realInput(seed: seed, width: 1024, height: 512, level: level)
                let nests = input.nests(seed: seed)
                XCTAssertTrue((1...5).contains(nests.count), "level \(level) seed \(seed): \(nests.count) nests")
                XCTAssertEqual(violations(of: nests, in: input), [], "level \(level) seed \(seed)")
                counts.append(nests.count)
                for nest in nests { histograms[level, default: [:]][nest.nestKind, default: 0] += 1 }
                if level == 1 && seed == DailyWorld.seeds.first { reportCallTime("real level 1 seed \(seed)", input) }
            }
            report("nests per level \(level): min \(counts.min() ?? 0) max \(counts.max() ?? 0); \(histograms[level, default: [:]])")
        }
    }

    /// Small real worlds; the 1024x512 ones are in the slow tier's matrix.
    func testPlacementValidity() throws {
        var total = 0
        for level in 1...8 {
            for seed in DailyWorld.seeds {
                let input = try realInput(seed: seed, width: 256, height: 128, level: level)
                let nests = input.nests(seed: seed)
                XCTAssertEqual(violations(of: nests, in: input), [], "level \(level) seed \(seed)")
                total += nests.count
            }
        }
        XCTAssertGreaterThan(total, 0)
        report("testPlacementValidity nests checked: \(total)")
    }

    // MARK: - Exclusion zones

    /// The accepted control: exactly these sites get a nest, and the checker
    /// agrees with it.
    private func assertNests(at sites: [(Int, Int)], in input: Input, _ message: String,
                             file: StaticString = #filePath, line: UInt = #line) {
        let nests = input.nests(seed: 1)
        let found = nests.map { [$0.position.x - input.layout.originX, $0.position.y - input.layout.originY] }
        XCTAssertEqual(found.sorted { $0.lexicographicallyPrecedes($1) }, sites.map { [$0.0, $0.1] },
                       message, file: file, line: line)
        XCTAssertEqual(violations(of: nests, in: input), [], message, file: file, line: line)
    }

    /// The rejected neighbour: no nest, and the checker refuses one there too.
    private func assertNoNest(at site: (Int, Int), in input: Input, _ message: String,
                              file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(input.nests(seed: 1), [], message, file: file, line: line)
        XCTAssertNotEqual(violations(of: [organicNest(at: site, in: input)], in: input), [],
                          message, file: file, line: line)
    }

    /// A level 1 nest the checker would accept wherever the rules allow one.
    private func organicNest(at site: (Int, Int), in input: Input) -> NestSpawn {
        NestSpawn(
            position: CellPosition(x: input.layout.worldX(site.0), y: input.layout.worldY(site.1)),
            nestKind: .organic, rosterIndices: [0], spawnIntervalTicks: 600, maxAliveCreatures: 2, rngSeed: 0)
    }

    /// A world whose only room is one 3x3 pocket.
    private func pocket(_ gx: Int, _ gy: Int) throws -> Synthetic {
        var world = try Synthetic()
        world.carve(gx, gy)
        return world
    }

    func testExclusionZones() throws {
        let control = try pocket(100, 40)
        assertNests(at: [(100, 40)], in: control.input(), "empty body on a solid floor")

        for body in [Material.solid, .water, .sanctuaryWall] {
            var filled = control
            filled[101, 41] = body
            assertNoNest(at: (100, 40), in: filled.input(), "body cell \(body)")
        }

        for floor in [Material.empty, .water, .sanctuaryWall] {
            var world = control
            world[101, 39] = floor
            assertNoNest(at: (100, 40), in: world.input(), "floor cell \(floor)")
        }

        // Spawn cell (17, 106).
        assertNests(at: [(32, 106)], in: try pocket(32, 106).input(), "15 from the spawn cell")
        assertNoNest(at: (31, 106), in: try pocket(31, 106).input(), "14 from the spawn cell")
        // Below it, column 25 is only 8 across, so the pocket's top row decides.
        assertNests(at: [(25, 89)], in: try pocket(25, 89).input(), "15 below the spawn cell")
        assertNoNest(at: (25, 90), in: try pocket(25, 90).input(), "14 below the spawn cell")

        // Shaft columns 8...14: a 3-wide nest keeps off columns 3...19.
        assertNests(at: [(20, 40)], in: try pocket(20, 40).input(), "right of the corridor")
        assertNoNest(at: (19, 40), in: try pocket(19, 40).input(), "in the corridor")

        // A 4-wide nest keeps off columns 2...20, one more than a 3-wide one.
        for (column, mechanicalAllowed) in [(21, true), (20, false)] {
            var world = try Synthetic()
            world.carve(column, 40, side: 4)
            let input = world.input(level: 2)
            var mechanicalColumns: Set<Int> = []
            for seed in UInt64(0)..<32 {
                let nests = input.nests(seed: seed)
                XCTAssertEqual(nests.count, 1)
                XCTAssertEqual(violations(of: nests, in: input), [])
                for nest in nests where nest.nestKind == .mechanical {
                    mechanicalColumns.insert(nest.position.x - input.layout.originX)
                }
            }
            XCTAssertEqual(mechanicalColumns, mechanicalAllowed ? [column] : [])
        }

        // The fall limit is capped at the world y of grid row 0, the bottom row.
        assertNests(at: [(100, 3)], in: try pocket(100, 3).input(), "above the fall limit margin")
        assertNoNest(at: (100, 2), in: try pocket(100, 2).input(), "within the fall limit margin")

        var beside = control.input()
        beside.creatureSpawns = [creature(at: (103, 42), in: beside)]
        assertNests(at: [(100, 40)], in: beside, "creature beside the pocket")
        var covering = control.input()
        covering.creatureSpawns = [creature(at: (102, 42), in: covering)]
        assertNoNest(at: (100, 40), in: covering, "creature on one pocket cell")

        assertNests(at: [(252, 40)], in: try pocket(252, 40).input(), "right border")
        assertNoNest(at: (253, 40), in: try pocket(253, 40).input(), "past the right border")
        assertNests(at: [(100, 124)], in: try pocket(100, 124).input(), "top border")
        assertNoNest(at: (100, 125), in: try pocket(100, 125).input(), "past the top border")

        // With a descent of 48 in a 64-row world the fall limit is below the grid.
        for (row, allowed) in [(1, true), (0, false)] {
            var world = try Synthetic(width: 128, height: 64)
            world.carve(60, row)
            var input = world.input(descent: 48)
            if allowed {
                assertNests(at: [(60, row)], in: input, "bottom border")
            } else {
                XCTAssertEqual(input.nests(seed: 1), [], "past the bottom border")
                // The floor row lies outside the world, so lift the band rule out of the way.
                input.bands = [CaveBiomeBand(name: "all", rowRange: 0...63)]
                XCTAssertEqual(input.nests(seed: 1), [], "past the bottom border")
                XCTAssertNotEqual(violations(of: [organicNest(at: (60, row), in: input)], in: input), [])
            }
        }

        var apart = control
        apart.carve(112, 40)
        assertNests(at: [(100, 40), (112, 40)], in: apart.input(), "centres 12 apart")
        var close = control
        close.carve(111, 40)
        let closeInput = close.input()
        XCTAssertEqual(closeInput.nests(seed: 1).count, 1, "centres 11 apart")
        XCTAssertNotEqual(
            violations(of: [organicNest(at: (100, 40), in: closeInput), organicNest(at: (111, 40), in: closeInput)],
                       in: closeInput), [])

        // A footprint's bottom row must lie in a band.
        for (row, allowed) in [(40, true), (39, false)] {
            var input = try pocket(100, row).input()
            input.bands = [CaveBiomeBand(name: "partial", rowRange: 40...60)]
            if allowed {
                assertNests(at: [(100, row)], in: input, "bottom row in the band")
            } else {
                assertNoNest(at: (100, row), in: input, "bottom row below the band")
            }
        }
    }

    private func creature(at site: (Int, Int), in input: Input) -> CreatureSpawn {
        CreatureSpawn(position: CellPosition(x: input.layout.worldX(site.0), y: input.layout.worldY(site.1)),
                      kind: .crawler)
    }

    // MARK: - Determinism, cap, variation

    func testDeterminism() throws {
        var world = try Synthetic()
        world.carve(100, 40, side: 4)
        world.carve(140, 40, side: 4)
        let input = world.input(level: 2)
        let nests = input.nests(seed: 7)
        XCTAssertEqual(nests, input.nests(seed: 7))

        // Legal grid sites: mechanical (100,40) and (140,40); organic (100,40),
        // (101,40), (140,40) and (141,40). Sites in one pocket are within 12 of
        // each other, so each pocket gets one nest. World = grid - (128, 64).
        // Interval, cap and seed are recorded output.
        XCTAssertEqual(nests, [
            NestSpawn(position: CellPosition(x: 12, y: -24), nestKind: .mechanical, rosterIndices: [0, 2],
                      spawnIntervalTicks: 695, maxAliveCreatures: 2, rngSeed: 4_814_752_627_879_596_307),
            NestSpawn(position: CellPosition(x: -28, y: -24), nestKind: .mechanical, rosterIndices: [0, 2],
                      spawnIntervalTicks: 762, maxAliveCreatures: 2, rngSeed: 11_156_816_989_100_837_566),
        ])
    }

    private func flatFloor(width: Int = 256, height: Int = 128) throws -> Synthetic {
        var world = try Synthetic(width: width, height: height)
        world.openAbove(floorRow: 39)
        return world
    }

    func testMaxNestsPerLevel() throws {
        let world = try flatFloor()
        for level in [1, 2, 5, 8] {
            let input = world.input(level: level)
            for seed in UInt64(1)...8 {
                let nests = input.nests(seed: seed)
                XCTAssertEqual(nests.count, 5, "level \(level) seed \(seed)")
                XCTAssertEqual(violations(of: nests, in: input), [], "level \(level) seed \(seed)")
            }
        }
    }

    func testBiomeVariation() throws {
        let world = try flatFloor()
        var histograms: [Int: [SpawnerNest.NestKind: Int]] = [:]
        for level in 1...8 {
            let input = world.input(level: level)
            for seed in UInt64(1)...32 {
                for nest in input.nests(seed: seed) {
                    histograms[level, default: [:]][nest.nestKind, default: 0] += 1
                }
            }
        }
        assertKinds(histograms)
    }

    func testBiomeNameChangesNests() throws {
        let input = try flatFloor().input(level: 2)
        var renamed = input
        renamed.biomeName = "elsewhere"
        let nests = input.nests(seed: 1)
        let other = renamed.nests(seed: 1)
        XCTAssertEqual(nests.count, 5)
        XCTAssertEqual(other.count, 5)
        XCTAssertNotEqual(nests.map(\.position), other.map(\.position))
    }

    func testSmallWorldAndEmptyRoster() throws {
        let small = try flatFloor(width: 128, height: 64)
        for level in [0, 1, 8, 9] {
            let input = small.input(level: level)
            XCTAssertEqual(violations(of: input.nests(seed: 1), in: input), [], "level \(level)")
        }

        let input = try flatFloor().input()
        XCTAssertFalse(input.nests(seed: 1).isEmpty, "precondition: the world has sites")
        XCTAssertEqual(
            generateNestSpawns(
                seed: 1, width: 256, height: 128, layout: input.layout, termination: input.termination,
                materialAt: input.materialAt, roster: [], biomeBands: input.bands, creatureSpawns: [],
                level: 1, biomeName: input.biomeName),
            [])
    }

    func testConfigTable() {
        XCTAssertEqual(NestBiomeConfig.levels.count, 8)
        for level in 1...8 {
            let kinds = NestBiomeConfig.kinds(forLevel: level)
            XCTAssertTrue((1...3).contains(kinds.count), "level \(level)")
            XCTAssertEqual(Set(kinds.map(\.nestKind)).count, kinds.count, "level \(level) repeats a kind")
            let roster = CaveBiomeRoster.config(forLevel: level, height: 512).creatureRoster
            for config in kinds {
                XCTAssertGreaterThan(config.weight, 0)
                XCTAssertGreaterThanOrEqual(config.spawnIntervalTicks.lowerBound, 300)
                XCTAssertLessThanOrEqual(config.spawnIntervalTicks.upperBound, 900)
                XCTAssertGreaterThanOrEqual(config.maxAliveCreatures.lowerBound, 2)
                XCTAssertLessThanOrEqual(config.maxAliveCreatures.upperBound, 4)
                XCTAssertFalse(config.creatureKinds.isEmpty)
                let offered = NestPlacement.eligibleRosterIndices(for: config, in: roster).map { roster[$0].kind }
                XCTAssertEqual(Set(offered), Set(config.creatureKinds), "level \(level) \(config.nestKind)")
            }
        }
        XCTAssertEqual(NestBiomeConfig.kinds(forLevel: 0), NestBiomeConfig.kinds(forLevel: 1))
        XCTAssertEqual(NestBiomeConfig.kinds(forLevel: 9), NestBiomeConfig.kinds(forLevel: 8))
    }

    func testPlacementTime() throws {
        reportCallTime("synthetic flat floor", try flatFloor(width: 1024, height: 512).input())
    }
}

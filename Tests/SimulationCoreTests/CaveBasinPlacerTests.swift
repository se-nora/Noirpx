import XCTest
@testable import SimulationCore

/// The basin pass on hand-built grids, without world generation.
final class CaveBasinPlacerTests: XCTestCase {
    /// Grids are indexed `[gy][gx]`; row `gy - 1` is below row `gy`.
    private typealias Grid = [[Material]]

    private static let width = 40
    private static let height = 32
    private static let floor = 10
    /// A position far enough from every grid to never matter.
    private static let farAway = (-1000, -1000)
    /// Draws the greatest depth, 24 rows.
    private static let deepestDraw: UInt64 = 23
    /// Draws the widest and deepest box, 28 by 24.
    private static let largest: UInt64 = (deepestDraw << 32) + 15
    /// Draws an outline that fills the whole box.
    private static let wholeBox: UInt64 = 0xffff_ffff_ffff_0000

    /// Asks for the largest box of every liquid, filled whole, and keeps the
    /// sites in row then column order.
    private static func largestShape(width: Int) -> (Int, Int) -> UInt64 {
        { gx, _ in gx / width == 3 ? wholeBox : largest }
    }

    private func rock(width: Int = width, height: Int = height) -> Grid {
        Grid(repeating: [Material](repeating: .solid, count: width), count: height)
    }

    private func carve(_ grid: inout Grid, columns: ClosedRange<Int>, rows: ClosedRange<Int>) {
        for gy in rows {
            for gx in columns { grid[gy][gx] = .empty }
        }
    }

    /// Rock around one cavern whose floor surface is `floor`.
    private func cavern(width: Int = width, height: Int = height) -> Grid {
        var grid = rock(width: width, height: height)
        carve(&grid, columns: 1...(width - 2), rows: (Self.floor + 1)...(height - 2))
        return grid
    }

    /// Rock around one open slot per range, so that each slot of five columns
    /// offers exactly one site.
    private func slots(_ columns: [ClosedRange<Int>], width: Int = 80, height: Int = height) -> Grid {
        var grid = rock(width: width, height: height)
        for slot in columns { carve(&grid, columns: slot, rows: (Self.floor + 1)...(height - 2)) }
        return grid
    }

    private func placer(for grid: Grid, weights: [Material: Double], limit: Int = 1, puddles: Int = 0,
                        bandRows: [ClosedRange<Int>]? = nil,
                        spawn: (Int, Int) = farAway, goal: (Int, Int) = farAway,
                        safetyRadius: Int = 12, excluded: Set<Int> = [], ambient: Int16 = 0,
                        hash: ((Int, Int) -> UInt64)? = nil) -> CaveBasinPlacer {
        let rows = bandRows ?? [0...(grid.count - 1)]
        return CaveBasinPlacer(
            width: grid[0].count, height: grid.count,
            bands: rows.map { CaveBasinPlacer.Band(rows: $0, pools: limit, puddles: puddles) },
            spawn: spawn, goal: goal, safetyRadius: safetyRadius, excluded: excluded,
            chance: { weights[$0] ?? 0 }, ambient: ambient, hash: hash ?? Self.largestShape(width: grid[0].count))
    }

    private func basins(in grid: Grid, with placer: CaveBasinPlacer) -> [CaveBasin] {
        var placed = grid
        return placer.place(in: &placed)
    }

    private func scattered() -> (Int, Int) -> UInt64 {
        let generator = CaveWorldGenerator(seed: 7, width: 64, height: 64)
        return { generator.hash2($0, $1) }
    }

    // MARK: - Draw

    func testDrawIsProportionalOverTheWholeRollRange() {
        let weights: [(Material, Double)] = [(.water, 1.5), (.oil, 0.8), (.blood, 0.5),
                                             (.slime, 2.0), (.acid, 0.05), (.lava, 0.0001)]
        let units = weights.map { CaveBasinPlacer.units($0.1) }
        XCTAssertEqual(units, [1500, 800, 500, 2000, 50, 1])
        let total = units.reduce(0, +)
        var counts: [Material: UInt64] = [:]
        for roll in 0..<total {
            guard let material = CaveBasinPlacer.draw(weights, roll: roll) else {
                return XCTFail("roll \(roll) drew nothing")
            }
            counts[material, default: 0] += 1
        }
        for (entry, share) in zip(weights, units) {
            XCTAssertEqual(counts[entry.0], share, "\(entry.0)")
        }
        XCTAssertEqual(CaveBasinPlacer.draw(weights, roll: total), .water)
    }

    func testDrawNeverPicksWeightZeroOrWhatIsNoLiquid() {
        let weights: [(Material, Double)] = [(.water, 0), (.oil, -1), (.lava, 0.3), (.acid, 0)]
        for roll in UInt64(0)..<600 {
            XCTAssertEqual(CaveBasinPlacer.draw(weights, roll: roll), .lava)
        }
        XCTAssertNil(CaveBasinPlacer.draw([(.water, 0), (.oil, -1)], roll: 3))
        XCTAssertNil(CaveBasinPlacer.draw([], roll: 3))

        let grid = cavern()
        let others: [Material: Double] = [.pitch: 1, .steam: 1, .water: 0]
        XCTAssertEqual(basins(in: grid, with: placer(for: grid, weights: others)), [])
    }

    func testABandMayHoldSeveralBasinsOfAnyLiquid() {
        let grid = cavern(width: 400)
        for liquid in CaveBasinPlacer.liquids {
            let placed = basins(in: grid, with: placer(for: grid, weights: [liquid: 1], limit: 3, hash: scattered()))
            XCTAssertEqual(placed.map(\.liquid), [liquid, liquid, liquid])
        }
    }

    func testEveryBiomeGivesEveryLiquidAChance() {
        let liquids = Set(Material.allCases.filter { $0.properties.phase == .liquid })
        XCTAssertEqual(Set(CaveBasinPlacer.liquids), liquids)
        for level in 1...8 {
            let config = CaveBiomeRoster.config(forLevel: level, height: 512)
            XCTAssertEqual(Set(config.basinLiquids.keys), liquids, "level \(level)")
            XCTAssertEqual(config.basinLiquids.values.reduce(0, +), 100, accuracy: 0.001, "level \(level)")
            for liquid in liquids { XCTAssertGreaterThan(config.basinChance(of: liquid), 0, "\(liquid) level \(level)") }
        }
    }

    func testALiquidABiomeDoesNotListStillGetsAChance() {
        let bands = CaveBiomeRoster.config(forLevel: 1, height: 512).bands
        let config = CaveBiomeConfig(bands: bands, basinLiquids: [.water: 70, .oil: 0])
        XCTAssertEqual(config.basinChance(of: .water), 70)
        XCTAssertEqual(config.basinChance(of: .oil), 0)
        XCTAssertEqual(config.basinChance(of: .slime), CaveBiomeConfig.unlistedBasinChance)
    }

    // MARK: - Sites

    func testEachLiquidIsPlacedOnAFittingFloor() {
        for liquid in CaveBasinPlacer.liquids {
            let original = cavern()
            var grid = original
            let placed = placer(for: grid, weights: [liquid: 1], hash: scattered()).place(in: &grid)
            guard let basin = placed.first, placed.count == 1 else {
                XCTFail("\(liquid): \(placed.count) basins")
                continue
            }
            XCTAssertEqual(basin.liquid, liquid)
            XCTAssertEqual(basin.rows.upperBound, Self.floor, "\(liquid)")
            XCTAssertTrue((5...28).contains(basin.columns.count), "\(liquid) \(basin.columns)")
            XCTAssertTrue((1...24).contains(basin.rows.count), "\(liquid) \(basin.rows)")

            var ring: Set<Int> = []
            var expected = original
            for key in basin.cells { expected[key / Self.width][key % Self.width] = liquid }
            if liquid == .acid || liquid == .magicLiquid {
                let highest = basin.rows.upperBound + (liquid == .magicLiquid ? 1 : 0)
                for gy in (basin.rows.lowerBound - 1)...highest {
                    for gx in (basin.columns.lowerBound - 1)...(basin.columns.upperBound + 1)
                    where !basin.cells.contains(gy * Self.width + gx) && touches(basin.cells, gx, gy, width: Self.width)
                        && original[gy][gx] == .solid {
                        ring.insert(gy * Self.width + gx)
                        expected[gy][gx] = .glass
                    }
                }
            }
            XCTAssertEqual(basin.lining, ring, "\(liquid)")
            XCTAssertEqual(grid, expected, "\(liquid)")
        }
    }

    /// Whether one of the cells is the cell or one of the eight around it.
    private func touches(_ cells: Set<Int>, _ gx: Int, _ gy: Int, width: Int) -> Bool {
        (gy - 1...gy + 1).contains { y in (gx - 1...gx + 1).contains { cells.contains(y * width + $0) } }
    }

    func testOutlinesDifferAndKeepTheWholeSurface() {
        let hash = scattered()
        for (width, depth) in [(5, 1), (5, 5), (10, 2), (16, 3), (5, 24), (28, 24)] {
            var outlines: Set<[Int]> = []
            for index in 0..<200 {
                let outline = CaveBasinPlacer.outline(width: width, depth: depth, pick: hash(index, depth))
                XCTAssertEqual(outline.count, width)
                XCTAssertTrue(outline.allSatisfy { (1...depth).contains($0) }, "\(width)x\(depth): \(outline)")
                outlines.insert(outline)
            }
            XCTAssertGreaterThanOrEqual(outlines.count, depth == 1 ? 1 : 10, "\(width)x\(depth)")
        }
        XCTAssertEqual(CaveBasinPlacer.outline(width: 9, depth: 4, pick: Self.wholeBox), [Int](repeating: 4, count: 9))
        // A slope over four columns on the left, over two on the right.
        XCTAssertEqual(CaveBasinPlacer.outline(width: 9, depth: 5, pick: Self.wholeBox | 0x0204),
                       [1, 2, 3, 4, 5, 5, 5, 3, 1])
        // The middle three columns rise by a row.
        XCTAssertEqual(CaveBasinPlacer.outline(width: 9, depth: 3, pick: Self.wholeBox & ~(3 << 18)),
                       [3, 3, 3, 2, 2, 2, 3, 3, 3])
    }

    func testPoolsDifferInSize() {
        let grid = cavern(width: 400)
        let hash = scattered()
        var widths: Set<Int> = [], depths: Set<Int> = []
        for shift in 0..<12 {
            for basin in basins(in: grid, with: placer(for: grid, weights: [.water: 1], limit: 5,
                                                       hash: { hash($0 + 5000 * shift, $1) })) {
                widths.insert(basin.columns.count)
                depths.insert(basin.rows.count)
            }
        }
        XCTAssertGreaterThanOrEqual(widths.count, 10, "\(widths.sorted())")
        // The floor lies ten rows up, with two rows of rock below a pool.
        XCTAssertEqual(depths, Set(1...8))
    }

    /// A pool may close over the witch: she sinks to the bottom of the deepest pool
    /// and gets out again over its sheer wall.
    func testEveryLiquidMayBeDeepAndTheWitchLeavesTheDeepestPool() throws {
        let surface = 30
        var grid = rock(width: 64, height: 80)
        carve(&grid, columns: 1...62, rows: (surface + 1)...78)
        for liquid in CaveBasinPlacer.liquids {
            let pool = basins(in: grid, with: placer(for: grid, weights: [liquid: 1])).first
            XCTAssertEqual(pool?.rows, (surface - 23)...surface, "\(liquid)")
            XCTAssertEqual(pool?.columns.count, 28, "\(liquid)")
        }
        let pool = try XCTUnwrap(placer(for: grid, weights: [.water: 1]).place(in: &grid).first)
        XCTAssertEqual(pool.cells.count, pool.columns.count * pool.rows.count, "sheer walls")
        XCTAssertGreaterThan(pool.rows.count, FixtureCharacter.height)

        var simulation = Simulation(seed: 5)
        for gy in grid.indices {
            for gx in grid[gy].indices where grid[gy][gx] != .empty {
                try simulation.enqueue(SimulationCommand(
                    tick: 1, position: CellPosition(x: gx, y: gy), material: grid[gy][gx]))
            }
        }
        try simulation.advance()

        var witch = FixtureCharacter(position: CellPosition(x: pool.columns.lowerBound + 8, y: surface + 1))
        func step(_ horizontal: Int, jump: Bool = false, heldJump: Bool = false) throws {
            try simulation.advance()
            try witch.advance(snapshot: simulation.snapshot, horizontal: horizontal, jump: jump, heldJump: heldJump)
        }
        for _ in 0..<120 { try step(0) }
        XCTAssertEqual(witch.position.y, pool.rows.lowerBound, "she stands on the bottom")
        XCTAssertTrue(witch.grounded)

        try step(1, jump: true, heldJump: true)
        for _ in 0..<60 where witch.position.x <= pool.columns.upperBound {
            try step(1, heldJump: true)
        }
        for _ in 0..<120 where !witch.grounded { try step(0) }
        XCTAssertGreaterThan(witch.position.x, pool.columns.upperBound)
        XCTAssertEqual(witch.position.y, surface + 1, "she stands beside the pool")
    }

    func testShortUnevenAndLowFloorsGetNoBasin() {
        func count(_ grid: Grid) -> Int {
            basins(in: grid, with: placer(for: grid, weights: [.water: 1])).count
        }
        XCTAssertEqual(count(slots([20...23])), 0, "4 columns")
        XCTAssertEqual(count(slots([20...24])), 1, "5 columns")

        var stepped = slots([20...27])
        XCTAssertEqual(count(stepped), 1, "8 level columns")
        for gx in 24...27 { stepped[Self.floor + 1][gx] = .solid }
        XCTAssertEqual(count(stepped), 0, "a step leaves 4 columns on each side")

        var low = rock(width: 80)
        carve(&low, columns: 1...78, rows: (Self.floor + 1)...(Self.floor + 15))
        XCTAssertEqual(count(low), 0, "15 open rows")
        carve(&low, columns: 1...78, rows: (Self.floor + 16)...(Self.floor + 16))
        XCTAssertEqual(count(low), 1, "16 open rows")
    }

    func testSpacingLimitMarginAndFairness() {
        // Spacing: two slots with 7 or 8 rock columns between them.
        for (between, expected) in [(7, 1), (8, 2)] {
            let grid = slots([10...14, (15 + between)...(19 + between)])
            let placed = basins(in: grid, with: placer(for: grid, weights: [.water: 1], limit: 2))
            XCTAssertEqual(placed.count, expected, "\(between) free columns")
        }
        let pair = slots([10...14, 50...54])
        XCTAssertEqual(basins(in: pair, with: placer(for: pair, weights: [.water: 1], limit: 1)).count, 1)
        XCTAssertEqual(basins(in: pair, with: placer(for: pair, weights: [.water: 1], limit: 0)).count, 0)

        // Margin between basins of different bands: the upper floor is four rows higher.
        // Lava keeps flames alight in the cells around it, so its basins lie one cell farther.
        for (liquid, widest, distance, expected) in [(Material.water, 28, 8, 1), (.water, 28, 9, 2),
                                                     (.lava, 28, 9, 1), (.lava, 28, 10, 2)] {
            let right = 2 + widest
            let upper = right + distance
            let grid = twoFloors(lowerSlot: 3...right, upperSlot: upper...(upper + 4))
            let placed = basins(in: grid, with: placer(for: grid, weights: [liquid: 1],
                                                       bandRows: [0...10, 11...31]))
            XCTAssertEqual(placed.count, expected, "\(liquid) basins \(distance) cells apart")
        }

        // Margin around hazards in the rock beside the one site at columns 20...24.
        let hazards: [Material] = [.water, .oil, .lava, .acid, .blood, .slime, .gunpowder,
                                   .ice, .permafrost, .fire, .pitch, .coal, .wood, .corpse]
        for hazard in hazards {
            for (distance, expected) in [(8, 0), (9, 1)] {
                var grid = slots([20...24])
                grid[Self.floor][20 - distance] = hazard
                XCTAssertEqual(basins(in: grid, with: placer(for: grid, weights: [.water: 1])).count, expected,
                               "\(hazard) \(distance) cells away")
            }
        }
        // Magic liquid turns the rock around it into falling matter, lava sets the
        // open cells around it alight: either hazard begins a cell before the liquid.
        for (distance, expected) in [(9, 0), (10, 1)] {
            var grid = slots([20...24])
            grid[Self.floor][20 - distance] = .magicLiquid
            XCTAssertEqual(basins(in: grid, with: placer(for: grid, weights: [.water: 1])).count, expected,
                           "magic liquid \(distance) cells away")
            grid[Self.floor][20 - distance] = .lava
            grid[Self.floor + 1][21 - distance] = .empty
            XCTAssertEqual(basins(in: grid, with: placer(for: grid, weights: [.water: 1])).count, expected,
                           "open lava \(distance) cells away")
        }
        for harmless in [Material.sand, .gold, .metal, .glass] {
            var grid = slots([20...24])
            grid[Self.floor][17] = harmless
            XCTAssertEqual(basins(in: grid, with: placer(for: grid, weights: [.water: 1])).count, 1, "\(harmless)")
        }

        // Fairness: spawn and goal at a distance from the liquid at columns 40...44.
        let site = slots([40...44])
        func liquids(_ weights: [Material: Double], spawn: (Int, Int), goal: (Int, Int)) -> [Material] {
            basins(in: site, with: placer(for: site, weights: weights, spawn: spawn, goal: goal)).map(\.liquid)
        }
        for (distance, expected) in [(11, [Material]()), (12, [.water])] {
            let point = (40 - distance, Self.floor)
            XCTAssertEqual(liquids([.water: 1], spawn: point, goal: Self.farAway), expected, "spawn \(distance)")
            XCTAssertEqual(liquids([.water: 1], spawn: Self.farAway, goal: point), expected, "goal \(distance)")
        }
        for strong in [Material.lava, .acid] {
            for (distance, expected) in [(31, [Material]()), (32, [strong])] {
                let point = (40 - distance, Self.floor)
                XCTAssertEqual(liquids([strong: 1], spawn: point, goal: Self.farAway), expected,
                               "\(strong) spawn \(distance)")
                XCTAssertEqual(liquids([strong: 1], spawn: Self.farAway, goal: point), expected,
                               "\(strong) goal \(distance)")
            }
        }
        XCTAssertEqual(liquids([.water: 1, .lava: 1000], spawn: (40 - 31, Self.floor), goal: Self.farAway),
                       [.water])
    }

    /// A floor at row 10 whose only open slot is `lowerSlot` and one at row 14
    /// whose only open slot is `upperSlot`.
    private func twoFloors(lowerSlot: ClosedRange<Int> = 3...18, upperSlot: ClosedRange<Int>) -> Grid {
        var grid = rock(width: 80)
        carve(&grid, columns: lowerSlot, rows: (Self.floor + 1)...30)
        carve(&grid, columns: upperSlot, rows: 15...30)
        return grid
    }

    func testGrowthStopsAtANeighbourAndAtSpawn() {
        /// The site at `first` comes before every other one.
        func ordered(first: Int, width: Int) -> (Int, Int) -> UInt64 {
            { x, y in x >= width ? Self.largestShape(width: width)(x, y) : (x == first ? 0 : 1) }
        }
        func shapes(_ placed: [CaveBasin]) -> [[Int]] {
            placed.map { [$0.columns.lowerBound, $0.columns.count, $0.rows.count] }
        }

        let open = cavern(width: 100)
        for (liquid, size) in [(Material.water, [3, 28, 8]), (.lava, [3, 28, 8])] {
            XCTAssertEqual(shapes(basins(in: open, with: placer(for: open, weights: [liquid: 1]))), [size])
        }

        // A basin of the same band nine cells past width 12.
        let neighbour = basins(in: open, with: placer(for: open, weights: [.water: 1], limit: 2,
                                                      hash: ordered(first: 23, width: 100)))
        XCTAssertEqual(shapes(neighbour), [[23, 28, 8], [3, 12, 8]])

        // A basin of another band nine cells past width 12; its own depth stops at the band edge.
        let stacked = twoFloors(upperSlot: 23...40)
        let other = basins(in: stacked, with: placer(for: stacked, weights: [.water: 1], bandRows: [0...10, 11...31],
                                                     hash: ordered(first: 23, width: 80)))
        XCTAssertEqual(shapes(other), [[23, 18, 2], [3, 12, 8]])

        for (liquid, column, size) in [(Material.water, 3 + 11 + 12, [3, 12, 8]),
                                       (.lava, 3 + 8 + 32, [3, 9, 8])] {
            let placed = basins(in: open, with: placer(for: open, weights: [liquid: 1],
                                                       spawn: (column, Self.floor)))
            XCTAssertEqual(shapes(placed), [size], "\(liquid)")
        }
    }

    func testCoalInTheMarginIsRejected() {
        for liquid in CaveBasinPlacer.liquids {
            for (column, expected) in [(18, 0), (11, 1)] {
                var grid = slots([20...24])
                grid[Self.floor + 1][column] = .coal
                XCTAssertEqual(basins(in: grid, with: placer(for: grid, weights: [liquid: 1])).count, expected,
                               "\(liquid) coal in column \(column)")
            }
        }
    }

    func testLoosePowderInTheMarginIsRejected() {
        for (below, expected) in [(Material.solid, 1), (.sand, 1), (.empty, 0)] {
            var grid = slots([20...24])
            grid[Self.floor + 2][16] = .gold
            for column in 15...17 { grid[Self.floor + 1][column] = below }
            XCTAssertEqual(basins(in: grid, with: placer(for: grid, weights: [.water: 1])).count, expected,
                           "gold above \(below)")
        }
    }

    func testMatterThatCanFallToTheFloorIsRejected() {
        let high = Self.floor + 30
        for material in [Material.gold, .slime, .water, .ice] {
            var grid = slots([20...24], height: 48)
            grid[high][23] = material
            XCTAssertEqual(basins(in: grid, with: placer(for: grid, weights: [.water: 1])).count, 0,
                           "\(material) high above")
            for column in 20...27 { grid[high - 1][column] = .solid }
            XCTAssertEqual(basins(in: grid, with: placer(for: grid, weights: [.water: 1])).count, 1,
                           "\(material) held on a shelf")
        }
    }

    func testMatterThatSlidesOffALedgeToTheSideIsRejected() {
        for (gap, expected) in [(Material.empty, 0), (.solid, 1)] {
            var grid = cavern(width: 40, height: 48)
            for column in 30...38 { grid[Self.floor + 30][column] = .solid }
            grid[Self.floor + 30][38] = gap
            for row in (Self.floor + 31)...(Self.floor + 33) {
                grid[row][30] = .solid
                grid[row][37] = .water
            }
            XCTAssertEqual(basins(in: grid, with: placer(for: grid, weights: [.water: 1])).count, expected,
                           "ledge end \(gap)")
        }
    }

    func testPowderThatSlidesAslantPastRockBesideItIsRejected() {
        let high = Self.floor + 30
        for material in [Material.sand, .coal, .gold] {
            for (diagonal, expected) in [(Material.empty, 0), (.solid, 1)] {
                var grid = slots([20...24], height: 48)
                for column in 22...23 { grid[high - 1][column] = .solid }
                grid[high - 1][24] = diagonal
                grid[high][22] = .solid
                grid[high][24] = .solid
                grid[high][23] = material
                XCTAssertEqual(basins(in: grid, with: placer(for: grid, weights: [.water: 1])).count, expected,
                               "\(material) beside rock over \(diagonal)")
            }
        }
    }

    func testGunpowderThatStepsThroughAThinFloorIsRejected() {
        let high = Self.floor + 30
        for (under, expected) in [(Material.empty, 0), (.solid, 1)] {
            var grid = slots([20...24], height: 48)
            for column in 22...24 { grid[high - 1][column] = .solid }
            grid[high - 2][23] = under
            grid[high][22] = .solid
            grid[high][24] = .solid
            grid[high][23] = .gunpowder
            XCTAssertEqual(basins(in: grid, with: placer(for: grid, weights: [.water: 1])).count, expected,
                           "gunpowder on one cell of rock over \(under)")
        }
    }

    func testGunpowderCanStepIntoACellThatFallingMatterLeaves() {
        for (below, isReached) in [(Material.sand, true), (.solid, false)] {
            var grid = rock()
            grid[Self.floor][10] = .empty
            grid[Self.floor + 1][10] = below
            grid[Self.floor + 3][10] = .gunpowder
            let key = (Self.floor + 3) * Self.width + 10
            XCTAssertEqual(CaveMatterReach(in: grid, ambient: 0)[key], isReached, "\(below) two below")
            XCTAssertEqual(ExpectedMatterReach(in: grid, ambient: 0).reaches(key), isReached, "reference, \(below) two below")
        }
    }

    /// A cavern with a shelf on the right, whose top row is 40 and whose left end
    /// is open, above a floor with room for a basin.
    private func cavernWithShelf() -> Grid {
        var grid = cavern(width: 40, height: 60)
        for row in 39...40 {
            for column in 30...38 { grid[row][column] = .solid }
        }
        return grid
    }

    func testMatterThatOverflowsAPocketIsRejected() {
        // The first slime fills the pocket, the next one rests on it and moves
        // over the lip and off the shelf.
        for (rows, expected) in [([43], 1), ([43, 44], 0), ([43, 46], 0)] {
            var grid = cavernWithShelf()
            grid[40][32] = .empty
            for row in rows { grid[row][32] = .slime }
            XCTAssertEqual(basins(in: grid, with: placer(for: grid, weights: [.water: 1])).count, expected,
                           "slime in rows \(rows) above a pocket of one cell")
        }
        for (layers, expected) in [(1, 1), (3, 0)] {
            var grid = cavernWithShelf()
            for column in 29...35 { grid[38][column] = .solid }
            carve(&grid, columns: 32...34, rows: 39...40)
            for row in 43..<(43 + layers) {
                for column in 32...34 { grid[row][column] = .slime }
            }
            XCTAssertEqual(basins(in: grid, with: placer(for: grid, weights: [.water: 1])).count, expected,
                           "\(layers) layers of slime above a pocket two deep")
        }
    }

    func testAStackThatTipsOverALipIsRejected() {
        // Five cells are too few for a pile as high as the lip, but they fall out
        // of their shaft as a column.
        for (count, expected) in [(2, 1), (5, 0)] {
            var grid = cavernWithShelf()
            for row in 41...43 { grid[row][30] = .solid }
            for row in 50..<(50 + count) {
                for column in 30...32 { grid[row][column] = column == 31 ? .ice : .solid }
            }
            XCTAssertEqual(basins(in: grid, with: placer(for: grid, weights: [.water: 1])).count, expected,
                           "\(count) cells of ice land behind a lip 3 high")
        }
    }

    func testRockThatMagicLiquidTurnsLooseIsRejected() {
        for (core, expected) in [(Material.metal, 1), (.magicLiquid, 0)] {
            var grid = slots([20...24], height: 48)
            for row in 39...41 {
                for column in 20...27 { grid[row][column] = .solid }
            }
            grid[40][23] = core
            XCTAssertEqual(basins(in: grid, with: placer(for: grid, weights: [.water: 1])).count, expected,
                           "\(core) in the rock above")
        }
    }

    func testAcidThatEatsIntoTheMarginIsRejected() {
        // The margin begins in column 13. Acid dissolves rock from column 12, not from 11.
        for (liquid, column, expected) in [(Material.water, 12, 1), (.acid, 11, 1), (.acid, 12, 0)] {
            var grid = slots([21...25])
            grid[Self.floor][column] = liquid
            XCTAssertEqual(basins(in: grid, with: placer(for: grid, weights: [.water: 1])).count, expected,
                           "\(liquid) in column \(column)")
        }
    }

    func testNoBandWithRoomForABasinSkipsTheSearch() {
        let original = cavern()
        var grid = original
        let idle = placer(for: grid, weights: [.water: 1], limit: 0, bandRows: [0...15, 16...31]) { _, _ in
            XCTFail("looked at a site")
            return 0
        }
        XCTAssertEqual(idle.place(in: &grid), [])
        XCTAssertEqual(grid, original)
    }

    func testLooseRimIsRejected() {
        for column in [19, 25] {
            for (rim, expected) in [(Material.solid, 1), (.sand, 0), (.gold, 0), (.topsoil, 0)] {
                var grid = slots([20...24])
                grid[Self.floor + 1][column] = rim
                XCTAssertEqual(basins(in: grid, with: placer(for: grid, weights: [.water: 1])).count, expected,
                               "\(rim) in column \(column)")
            }
        }
    }

    func testExcludedCellsAndBandEdgesRejectTheSite() {
        let grid = slots([20...24])
        func count(excluding gx: Int, _ gy: Int) -> Int {
            basins(in: grid, with: placer(for: grid, weights: [.water: 1],
                                          excluded: [gy * 80 + gx], hash: { _, _ in 0 })).count
        }
        XCTAssertEqual(count(excluding: 18, Self.floor), 0, "rock beside")
        XCTAssertEqual(count(excluding: 26, Self.floor - 2), 0, "rock below")
        XCTAssertEqual(count(excluding: 24, Self.floor + 16), 0, "headroom")
        XCTAssertEqual(count(excluding: 24, Self.floor + 17), 1, "above the headroom")
        XCTAssertEqual(count(excluding: 17, Self.floor), 1, "past the rock")

        // The smallest shape's rock reaches from row 8 to the surface.
        func count(bands: [ClosedRange<Int>]) -> Int {
            basins(in: grid, with: placer(for: grid, weights: [.water: 1], bandRows: bands)).count
        }
        XCTAssertEqual(count(bands: [0...7, 8...31]), 1)
        XCTAssertEqual(count(bands: [0...8, 9...31]), 0)
    }

    func testSmallGridPlacesNothing() {
        for (width, height) in [(1, 1), (3, 3), (8, 8), (10, 32), (40, 20), (8, 40), (40, 8)] {
            var grid = rock(width: width, height: height)
            if width > 2 && height > 6 { carve(&grid, columns: 1...(width - 2), rows: 5...(height - 2)) }
            let original = grid
            let placed = placer(for: grid, weights: [.water: 1]).place(in: &grid)
            XCTAssertEqual(placed, [], "\(width)x\(height)")
            XCTAssertEqual(grid, original, "\(width)x\(height)")
        }
    }

    // MARK: - Puddles

    /// Rock around a cavern whose floor has a bowl in the middle: 9 wide at the
    /// floor's own row and 5 wide in the row below.
    private func bowl(height: Int = height) -> Grid {
        var grid = cavern(height: height)
        carve(&grid, columns: 16...24, rows: Self.floor...Self.floor)
        carve(&grid, columns: 18...22, rows: (Self.floor - 1)...(Self.floor - 1))
        return grid
    }

    /// The puddles of a grid without room for pools, by default drawn as deep as
    /// they may be.
    private func puddles(in grid: Grid, weights: [Material: Double], limit: Int = 1,
                         spawn: (Int, Int) = farAway, excluded: Set<Int> = [], ambient: Int16 = 0,
                         hash: @escaping (Int, Int) -> UInt64 = { _, _ in CaveBasinPlacerTests.deepestDraw }) -> [CaveBasin] {
        basins(in: grid, with: placer(for: grid, weights: weights, limit: 0, puddles: limit,
                                      spawn: spawn, excluded: excluded, ambient: ambient, hash: hash))
    }

    private func keys(_ columns: ClosedRange<Int>, _ row: Int) -> Set<Int> { Set(columns.map { row * Self.width + $0 }) }

    func testAPuddleFillsItsHollowUpToTheRim() throws {
        for liquid in [Material.water, .oil, .blood, .slime] {
            let original = bowl()
            var grid = original
            let placed = placer(for: grid, weights: [liquid: 1], limit: 0, puddles: 3, hash: { _, _ in Self.deepestDraw }).place(in: &grid)
            XCTAssertEqual(placed.count, 1, "\(liquid)")
            let puddle = try XCTUnwrap(placed.first)
            XCTAssertEqual(puddle.kind, .puddle)
            XCTAssertEqual(puddle.cells, keys(16...24, Self.floor).union(keys(18...22, Self.floor - 1)), "\(liquid)")
            XCTAssertEqual(puddle.lining, [])
            var expected = original
            for key in puddle.cells { expected[key / Self.width][key % Self.width] = liquid }
            XCTAssertEqual(grid, expected, "\(liquid)")
        }
        // The draw may leave the hollow part full.
        XCTAssertEqual(puddles(in: bowl(), weights: [.water: 1], hash: { _, _ in 0 }).map(\.cells),
                       [keys(18...22, Self.floor - 1)])
    }

    /// Two bottoms under one wide surface are one hollow, however wide it is.
    func testAPuddleMayBeAsWideAsItsHollow() {
        let width = 200
        var grid = cavern(width: width)
        carve(&grid, columns: 10...180, rows: Self.floor...Self.floor)
        carve(&grid, columns: 10...60, rows: (Self.floor - 1)...(Self.floor - 1))
        carve(&grid, columns: 100...180, rows: (Self.floor - 1)...(Self.floor - 1))
        var expected = Set((10...180).map { Self.floor * width + $0 })
        for column in Array(10...60) + Array(100...180) { expected.insert((Self.floor - 1) * width + column) }
        let placed = basins(in: grid, with: placer(for: grid, weights: [.water: 1], limit: 0, puddles: 3,
                                                   hash: { _, _ in Self.deepestDraw }))
        XCTAssertEqual(placed.map(\.cells), [expected])
    }

    /// The lowest row is four wide, too narrow for a surface, and the draw asks for
    /// one row. Only a band that would stay short fills such a hollow deeper.
    func testAShortBandFillsAHollowDeeperThanDrawn() {
        var narrow = bowl()
        narrow[Self.floor - 1][22] = .solid
        let whole = keys(16...24, Self.floor).union(keys(18...21, Self.floor - 1))
        XCTAssertEqual(puddles(in: narrow, weights: [.water: 1], hash: { _, _ in 0 }).map(\.cells), [whole])

        // A hollow that fits as drawn comes first, whatever the order of the sites.
        var both = narrow
        carve(&both, columns: 3...7, rows: Self.floor...Self.floor)
        XCTAssertEqual(puddles(in: both, weights: [.water: 1], hash: { _, _ in 0 }).map(\.cells), [keys(3...7, Self.floor)])
    }

    func testReactivePuddlesLieInPlainRockOrGlass() {
        for liquid in [Material.lava, .acid, .magicLiquid] {
            let placed = puddles(in: bowl(), weights: [liquid: 1])
            XCTAssertEqual(placed.map(\.cells), [keys(16...24, Self.floor).union(keys(18...22, Self.floor - 1))], "\(liquid)")
            XCTAssertEqual(placed.first?.lining.count, liquid == .lava ? 0 : 15)

            var banked = bowl()
            banked[Self.floor - 1][17] = .glass
            XCTAssertEqual(puddles(in: banked, weights: [liquid: 1]), [], "\(liquid) beside glass")
            XCTAssertEqual(puddles(in: banked, weights: [.water: 1]).count, 1)
        }
    }

    func testAHollowThatLeaksOrIsCoveredGetsNoPuddle() {
        var leaking = bowl()
        carve(&leaking, columns: 20...20, rows: 1...(Self.floor - 2))
        XCTAssertEqual(puddles(in: leaking, weights: [.water: 1]).filter { $0.cells.contains((Self.floor - 1) * Self.width + 20) }, [])

        // Four open cells at the surface are too few, five are enough.
        for (covered, expected) in [(20...24, 0), (21...24, 1)] {
            var grid = bowl()
            for column in covered { grid[Self.floor + 1][column] = .metal }
            for column in 18...22 { grid[Self.floor - 1][column] = .solid }
            XCTAssertEqual(puddles(in: grid, weights: [.water: 1]).count, expected, "covered at \(covered)")
        }
    }

    func testWhatMayFallIntoAPuddle() {
        // Each falls from above; the liquids below take it or not.
        let harmful: [Material: Set<Material>] = [
            .gold: [], .sand: [], .ice: [], .water: [], .oil: [], .slime: [.blood], .blood: [.slime]]
        for (falling, refused) in harmful {
            for liquid in CaveBasinPlacer.liquids {
                var grid = bowl(height: 48)
                grid[Self.floor + 30][20] = falling
                let strong = [.lava, .acid, .magicLiquid].contains(liquid)
                XCTAssertEqual(puddles(in: grid, weights: [liquid: 1]).count,
                               strong || refused.contains(liquid) ? 0 : 1, "\(falling) into \(liquid)")
            }
        }
        for reactive in [Material.lava, .acid, .magicLiquid] {
            var grid = bowl(height: 48)
            grid[Self.floor + 30][20] = reactive
            for liquid in CaveBasinPlacer.liquids {
                XCTAssertEqual(puddles(in: grid, weights: [liquid: 1]), [], "\(reactive) into \(liquid)")
            }
        }
    }

    func testAPuddleKeepsClearOfWhatItReactsWith() {
        let refused: [Material: Set<Material>] = [
            .lava: [.water, .oil, .blood, .slime], .acid: [.water, .oil, .blood, .slime],
            .fire: [.water, .oil, .blood, .slime], .blood: [.slime], .slime: [.blood], .water: [], .ice: [], .coal: []]
        for (neighbour, liquids) in refused {
            for liquid in [Material.water, .oil, .blood, .slime] {
                for (distance, near) in [(8, true), (11, false)] {
                    var grid = bowl()
                    grid[Self.floor - 1][16 - distance] = neighbour
                    // The lower level starts two columns further in.
                    XCTAssertEqual(puddles(in: grid, weights: [liquid: 1]).map(\.cells.count),
                                   [near && liquids.contains(liquid) ? 5 : 14], "\(neighbour) \(distance) cells from \(liquid)")
                    grid[Self.floor - 1][18 - 8] = neighbour
                    XCTAssertEqual(puddles(in: grid, weights: [liquid: 1]).count, liquids.contains(liquid) ? 0 : 1,
                                   "\(neighbour) 8 cells from the lower level of \(liquid)")
                }
            }
        }
    }

    func testAPuddleNeedsABankThatStays() {
        // Sand on rock stays, sand with an open cell aslant below it slips in.
        var steady = bowl()
        for column in 14...15 { steady[Self.floor][column] = .sand }
        XCTAssertEqual(puddles(in: steady, weights: [.water: 1]).map(\.cells.count), [14], "sand on rock")
        for column in 16...24 { steady[Self.floor - 2][column] = .sand }
        XCTAssertEqual(puddles(in: steady, weights: [.water: 1]).map(\.cells.count), [14], "sand below")
        for column in 15...25 { steady[Self.floor - 1][column] = column < 18 || column > 22 ? .sand : .empty }
        carve(&steady, columns: 18...22, rows: (Self.floor - 2)...(Self.floor - 2))
        XCTAssertEqual(puddles(in: steady, weights: [.water: 1]).filter { $0.rows.upperBound >= Self.floor - 1 }, [],
                       "banks of sand over open cells")
    }

    func testIceIsABankOnlyWhereItStaysFrozen() {
        // A bank of ice, one of sand that rests on ice, and one of permafrost.
        var ice = bowl(), sand = bowl(), permafrost = bowl()
        for column in 14...15 {
            ice[Self.floor][column] = .ice
            sand[Self.floor][column] = .sand
            permafrost[Self.floor][column] = .permafrost
        }
        sand[Self.floor - 1][14] = .ice
        for level in 1...8 {
            let ambient = CaveBiomeRoster.ambientTemperature(forLevel: level)
            let melts = ambient >= ThermalCellState.temperature(celsius: 0)
            for (name, grid, cells) in [("ice", ice, melts ? 5 : 14), ("sand on ice", sand, melts ? 5 : 14),
                                        ("permafrost", permafrost, 14)] {
                XCTAssertEqual(puddles(in: grid, weights: [.water: 1], ambient: ambient).map(\.cells.count), [cells],
                               "\(name) on level \(level)")
            }
        }
        XCTAssertEqual((1...8).filter { CaveBiomeRoster.ambientTemperature(forLevel: $0) < ThermalCellState.temperature(celsius: 0) },
                       [5], "the one frozen biome")
    }

    func testPuddlesCountApartFromPools() {
        let hash = scattered()
        var grid = cavern(width: 200)
        for left in [20, 60, 100] { carve(&grid, columns: left...(left + 8), rows: Self.floor...Self.floor) }
        func count(pools: Int, puddles: Int) -> [CaveBasin.Kind: Int] {
            basins(in: grid, with: placer(for: grid, weights: [.water: 1], limit: pools, puddles: puddles,
                                          hash: hash))
                .reduce(into: [:]) { $0[$1.kind, default: 0] += 1 }
        }
        XCTAssertEqual(count(pools: 1, puddles: 2), [.pool: 1, .puddle: 2])
        XCTAssertEqual(count(pools: 1, puddles: 0), [.pool: 1])
        XCTAssertEqual(count(pools: 0, puddles: 9), [.puddle: 3])
    }

    func testExcludedCellsSpawnAndBandEdgesKeepPuddlesOut() {
        let grid = bowl()
        let low = [keys(18...22, Self.floor - 1)]
        XCTAssertEqual(puddles(in: grid, weights: [.water: 1], excluded: [Self.floor * Self.width + 16]).map(\.cells), low)
        XCTAssertEqual(puddles(in: grid, weights: [.water: 1], excluded: [(Self.floor - 1) * Self.width + 18]), [])
        XCTAssertEqual(puddles(in: grid, weights: [.water: 1], spawn: (5, Self.floor)).map(\.cells), low)
        XCTAssertEqual(puddles(in: grid, weights: [.water: 1], spawn: (7, Self.floor)), [])
        for (edge, expected) in [(7, 1), (8, 0)] {
            let placed = basins(in: grid, with: placer(for: grid, weights: [.water: 1], limit: 0, puddles: 1,
                                                       bandRows: [0...edge, (edge + 1)...31], hash: { _, _ in Self.deepestDraw }))
            XCTAssertEqual(placed.count, expected, "a band ends at row \(edge)")
        }
    }

    /// Gold lands in a puddle on a ledge, whose liquid then runs over the edge: no
    /// pool lies below it, and no blood below slime. The hollow below the slime is
    /// filled with slime instead.
    func testWhatAStirredPuddleSpillsIsFollowed() {
        func ledge(falling: Material) -> Grid {
            var grid = cavern(width: Self.width, height: 60)
            for row in 36...40 {
                for column in 20...38 { grid[row][column] = .solid }
            }
            carve(&grid, columns: 24...30, rows: 40...40)
            grid[55][27] = falling
            return grid
        }
        func kinds(_ grid: Grid) -> [CaveBasin.Kind] {
            basins(in: grid, with: placer(for: grid, weights: [.water: 1], limit: 1, puddles: 1)).map(\.kind)
        }
        XCTAssertEqual(kinds(ledge(falling: .metal)), [.puddle, .pool])
        XCTAssertEqual(kinds(ledge(falling: .gold)), [.puddle])

        // The roll gives the upper puddle the last of the two liquids, the lower one the first.
        XCTAssertEqual(CaveBasinPlacer.liquids.filter([.blood, .slime].contains), [.blood, .slime])
        for (falling, expected) in [(Material.metal, [Material.slime, .blood]), (.gold, [.slime, .slime])] {
            var grid = ledge(falling: falling)
            carve(&grid, columns: 8...14, rows: Self.floor...Self.floor)
            let placed = basins(in: grid, with: CaveBasinPlacer(
                width: Self.width, height: 60,
                bands: [0...20, 21...59].map { CaveBasinPlacer.Band(rows: $0, pools: 0, puddles: 1) },
                spawn: Self.farAway, goal: Self.farAway, safetyRadius: 12, excluded: [],
                chance: { $0 == .slime || $0 == .blood ? 1 : 0 }, ambient: 0,
                hash: { $0 < 6 * Self.width ? Self.deepestDraw : ($1 > 20 ? 1999 : 0) }))
            XCTAssertEqual(placed.sorted { $0.rows.lowerBound > $1.rows.lowerBound }.map(\.liquid), expected,
                           "\(falling) falls into the slime")
        }
    }

    // MARK: - Rest

    func testHandBuiltBasinsRestFor300Ticks() throws {
        for kind in [CaveBasin.Kind.pool, .puddle] {
            let ambients = Set((1...8).map(CaveBiomeRoster.ambientTemperature(forLevel:))).sorted()
            for liquid in CaveBasinPlacer.liquids {
                var grid = kind == .pool ? cavern() : bowl()
                let placed = placer(for: grid, weights: [liquid: 1], limit: kind == .pool ? 1 : 0,
                                    puddles: kind == .pool ? 0 : 1, hash: scattered()).place(in: &grid)
                let basin = try XCTUnwrap(placed.first, "\(liquid) \(kind)")

                for ambient in ambients {
                    var simulation = Simulation(seed: 5)
                    simulation.ambientField = .uniform(ambient)
                    for gy in 0..<Self.height {
                        for gx in 0..<Self.width where grid[gy][gx] != .empty {
                            try simulation.enqueue(SimulationCommand(
                                tick: 1, position: CellPosition(x: gx, y: gy), material: grid[gy][gx]))
                        }
                    }
                    // One tick places the cells; 300 more run without input.
                    for _ in 0...300 { try simulation.advance() }

                    let snapshot = simulation.snapshot
                    let flames = (basin.columns.lowerBound - 1)...(basin.columns.upperBound + 1)
                    var changed: [String] = []
                    for gy in 0..<Self.height {
                        for gx in 0..<Self.width {
                            let material = try snapshot.material(at: CellPosition(x: gx, y: gy))
                            let fireAboveLava = liquid == .lava && material == .fire && grid[gy][gx] == .empty
                                && gy == basin.rows.upperBound + 1 && flames.contains(gx)
                            if material != grid[gy][gx] && !fireAboveLava {
                                changed.append("(\(gx), \(gy)) \(grid[gy][gx]) -> \(material)")
                            }
                        }
                    }
                    XCTAssertTrue(changed.isEmpty,
                                  "\(liquid) \(kind) at ambient \(ambient): \(changed.count) cells changed, first \(changed.prefix(5))")
                }
            }
        }
    }
}

/// Puts open bodies of liquid into cavern floors: puddles into the hollows the cave
/// already has, and pools it cuts into level floors. A pool only turns `.solid`
/// cells into liquid or glass; a puddle fills open cells that lie below its rim.
struct CaveBasinPlacer {
    struct Band {
        let rows: ClosedRange<Int>
        /// Pools and puddles the band holds at most, each over all liquids.
        let pools: Int
        let puddles: Int
    }

    static let liquids: [Material] = Material.allCases.filter { $0.properties.phase == .liquid }
    /// Liquids that hurt the witch and keep farther from the spawn and the goal.
    private static let harmful: Set<Material> = [.lava, .acid]
    /// Liquids that eat or turn the rock around them and lie in glass.
    private static let lined: Set<Material> = [.acid, .magicLiquid]
    private static let widths = 5...28
    /// A basin may be deeper than the witch is tall.
    private static let depths = 1...24
    /// What no liquid may meet: it burns, boils, dissolves or turns to rock.
    private static let reactive: Set<Material> = [.lava, .fire, .acid, .magicLiquid]
    /// Rock beside and below the liquid.
    private static let rockThickness = 2
    /// Open rows above a pool, as many as the witch is tall: a pool under a lower
    /// ceiling would take the place of one she can get to.
    private static let headroom = 16
    /// No other liquid, hazard or loose powder lies this close to a basin
    /// (Chebyshev).
    private static let clearance = 8
    private static let harmfulRadius = 32

    let width: Int, height: Int
    let bands: [Band]
    let spawn: (Int, Int), goal: (Int, Int)
    let safetyRadius: Int
    /// Keys of the cells no basin, its rock or its headroom may touch.
    let excluded: Set<Int>
    /// How likely a basin holds a liquid, relative to the other liquids.
    let chance: (Material) -> Double
    /// Temperature of the cave's surroundings, which melts its ice at 0 °C or more.
    let ambient: Int16
    let hash: (Int, Int) -> UInt64

    /// The box a pool is cut into.
    private struct Shape {
        let columns: ClosedRange<Int>
        let rows: ClosedRange<Int>

        init(left: Int, surface: Int, width: Int, depth: Int) {
            columns = left...(left + width - 1)
            rows = (surface - depth + 1)...surface
        }
    }

    /// Summed-area table that tells whether a rectangle holds a marked cell.
    private struct Marks {
        private let stride: Int
        private var sums: [Int32]

        init(width: Int, height: Int, marked: (Int, Int) -> Bool) {
            stride = width + 1
            sums = [Int32](repeating: 0, count: stride * (height + 1))
            for gy in 0..<height {
                var inRow: Int32 = 0
                for gx in 0..<width {
                    if marked(gx, gy) { inRow += 1 }
                    sums[(gy + 1) * stride + gx + 1] = sums[gy * stride + gx + 1] + inRow
                }
            }
        }

        func any(_ columns: ClosedRange<Int>, _ rows: ClosedRange<Int>) -> Bool {
            let bottom = rows.lowerBound * stride
            let top = (rows.upperBound + 1) * stride
            let left = columns.lowerBound
            let right = columns.upperBound + 1
            return sums[top + right] - sums[top + left] != sums[bottom + right] - sums[bottom + left]
        }
    }

    /// What the rules read from the grid as it was before the first basin.
    private struct Terrain {
        let notRock: Marks
        let notOpen: Marks
        let hazard: Marks
        let excluded: Marks
        /// Lava with its flames, fire, acid with its reach, and what magic liquid
        /// turns.
        let reactive: Marks
        let blood: Marks
        let slime: Marks
    }

    /// Places puddles and then pools until every band is at its limit or no site is
    /// left. Every rule only tightens as basins appear, so one pass over the sites
    /// in hashed order is enough for the pools.
    func place(in grid: inout [[Material]]) -> [CaveBasin] {
        guard bands.contains(where: { $0.pools > 0 || $0.puddles > 0 }) else { return [] }
        let matter = CaveMatterReach(in: grid, ambient: ambient)
        let acid = AcidContainment(width: width, height: height).reach(in: grid)
        func isReactive(_ gx: Int, _ gy: Int) -> Bool {
            Self.reactive.contains(grid[gy][gx]) || Self.isFlame(in: grid, column: gx, row: gy)
                || matter.turned.contains(gy * width + gx) || acid[gy * width + gx]
        }
        let terrain = Terrain(
            notRock: Marks(width: width, height: height) { grid[$1][$0] != .solid },
            notOpen: Marks(width: width, height: height) { grid[$1][$0] != .empty },
            hazard: Marks(width: width, height: height) {
                Self.isHazard(grid[$1][$0]) || Self.isLoose(in: grid, column: $0, row: $1) || isReactive($0, $1)
            },
            excluded: Marks(width: width, height: height) { excluded.contains($1 * width + $0) },
            reactive: Marks(width: width, height: height, marked: isReactive),
            blood: Marks(width: width, height: height) { grid[$1][$0] == .blood },
            slime: Marks(width: width, height: height) { grid[$1][$0] == .slime })

        var basins: [CaveBasin] = []
        let spread = placePuddles(in: &grid, on: terrain, matter: matter, basins: &basins)
        let reached = Marks(width: width, height: height) { spread[$1 * width + $0] }
        placePools(in: &grid, on: terrain, reached: reached, basins: &basins)
        return basins
    }

    // MARK: - Puddles

    /// A place where a hollow starts.
    private struct PuddleSite {
        let order: UInt64
        let bottom: Int
        let band: Int
        /// The drawn depth, and the hollow at every surface within it.
        let deepest: Int
        let levels: [CaveHollow]
    }

    /// Fills hollows until every band is at its limit or no hollow is left that
    /// fits. A puddle drained again leaves its place to another hollow or liquid.
    /// Returns where loose matter gets to with the puddles filled.
    private func placePuddles(in grid: inout [[Material]], on terrain: Terrain, matter: CaveMatterReach,
                              basins: inout [CaveBasin]) -> CaveMatterReach {
        let sites = puddleSites(in: grid)
        // A hollow is open cells, and a puddle keeps clear of every other one, so
        // the cave as it was tells all there is to know.
        let cave = grid
        var spread = matter
        var drained: [CaveBasin] = []
        while true {
            let placed = basins.count, refused = drained.count
            // A hollow with no place for a liquid within its drawn depth is filled
            // deeper only where its band would stay short.
            for isDeeper in [false, true] {
                for site in sites where hasRoom(for: .puddle, band: site.band, basins: basins) {
                    let levels = isDeeper
                        ? CaveHollow.levels(over: site.bottom, in: cave, deepest: Self.depths.upperBound)
                            .filter { $0.rows.count > site.deepest }
                        : site.levels.reversed()
                    var hollows: [Material: CaveHollow] = [:]
                    for liquid in Self.liquids {
                        hollows[liquid] = levels.first { hollow in
                            isClear(hollow.columns, hollow.rows, of: liquid, basins: basins)
                                && !drained.contains { $0.liquid == liquid && $0.cells == hollow.cells }
                                && band(of: hollow, for: liquid, on: terrain, matter: spread, in: cave) == site.band
                        }
                    }
                    let eligible = Self.liquids.filter { hollows[$0] != nil }.map { ($0, chance($0)) }
                    guard let liquid = Self.draw(eligible, roll: hash(site.bottom % width + 6 * width, site.bottom / width)),
                          let hollow = hollows[liquid] else { continue }
                    basins.append(write(liquid, kind: .puddle, cells: hollow.cells, band: site.band, into: &grid))
                }
            }
            guard basins.count > placed else { return spread }
            spread = settle(&basins, in: &grid, drained: &drained)
            guard drained.count > refused else { return spread }
        }
    }

    /// Where hollows start, in the order they are tried.
    private func puddleSites(in grid: [[Material]]) -> [PuddleSite] {
        // Columns past the grid give a site further independent values; the pools
        // use the first four.
        CaveHollow.bottoms(in: grid).compactMap { bottom -> PuddleSite? in
            let column = bottom % width, row = bottom / width
            let deepest = 1 + Int(hash(column + 5 * width, row) % UInt64(Self.depths.upperBound))
            let levels = CaveHollow.levels(over: bottom, in: grid, deepest: deepest)
            guard let largest = levels.last, let band = bands.firstIndex(where: { $0.rows.contains(row) }) else { return nil }
            // Most hollows are a shallow dent; a larger one comes sooner by its size.
            return PuddleSite(order: hash(column + 4 * width, row) / UInt64(largest.cells.count), bottom: bottom,
                              band: band, deepest: deepest, levels: levels)
        }
        .sorted { ($0.order, $0.bottom) < ($1.order, $1.bottom) }
    }

    /// The band of a hollow that can hold a liquid, nil when it breaks a rule about
    /// the terrain.
    private func band(of hollow: CaveHollow, for liquid: Material, on terrain: Terrain,
                      matter: CaveMatterReach, in grid: [[Material]]) -> Int? {
        let surface = hollow.rows.upperBound
        guard hollow.cells.count(where: { $0 / width == surface && grid[surface + 1][$0 % width] == .empty })
                >= Self.widths.lowerBound,
              distanceToStart(hollow.columns, hollow.rows) >= radius(of: liquid),
              hollow.cells.isDisjoint(with: excluded) else { return nil }

        let margin = margin(hollow.columns, hollow.rows)
        let conflicts: [Marks] = switch liquid {
        case _ where Self.reactive.contains(liquid): [terrain.hazard]
        case .blood: [terrain.reactive, terrain.slime]
        case .slime: [terrain.reactive, terrain.blood]
        default: [terrain.reactive]
        }
        guard !conflicts.contains(where: { $0.any(margin.columns, margin.rows) }),
              isUndisturbed(hollow.cells, of: liquid, by: matter) else { return nil }

        // What holds the liquid is solid and stays where it is.
        let holdsLiquid = lining(of: hollow.cells, for: liquid, in: grid).allSatisfy { key in
            let material = grid[key / width][key % width]
            if Self.reactive.contains(liquid) { return material == .solid && !excluded.contains(key) }
            return !matter.leaves(key) && material.properties.phase != .liquid
        }
        guard holdsLiquid else { return nil }
        return bands.firstIndex { $0.rows.contains(hollow.rows.lowerBound - 1) && $0.rows.contains(surface) }
    }

    /// Whether no matter comes into a puddle that its liquid reacts with. Into one
    /// that reacts with everything nothing may come at all.
    private func isUndisturbed(_ cells: Set<Int>, of liquid: Material, by matter: CaveMatterReach) -> Bool {
        if Self.reactive.contains(liquid) { return !cells.contains { matter[$0] || matter[$0 + width] } }
        var unwanted = Self.reactive
        if liquid == .blood { unwanted.insert(.slime) }
        if liquid == .slime { unwanted.insert(.blood) }
        return !cells.contains { matter.reaches($0, anyOf: unwanted) || matter.reaches($0 + width, anyOf: unwanted) }
    }

    /// Follows loose matter once more, now that it lands on top of the puddles and
    /// may push their liquid over the rim, and drains a puddle that it would bring
    /// something unwanted to. Returns where the matter gets to in the end.
    private func settle(_ puddles: inout [CaveBasin], in grid: inout [[Material]],
                        drained: inout [CaveBasin]) -> CaveMatterReach {
        while true {
            var spread = CaveMatterReach(in: grid, ambient: ambient)
            for puddle in puddles { spread.mix(puddle.liquid, from: puddle.cells) }
            guard let index = puddles.firstIndex(where: { !isUndisturbed($0.cells, of: $0.liquid, by: spread) }) else {
                return spread
            }
            let puddle = puddles.remove(at: index)
            for key in puddle.cells { grid[key / width][key % width] = .empty }
            for key in puddle.lining { grid[key / width][key % width] = .solid }
            drained.append(puddle)
        }
    }

    // MARK: - Pools

    private func placePools(in grid: inout [[Material]], on terrain: Terrain, reached: Marks, basins: inout [CaveBasin]) {
        // The smallest shape at every position; the bounds are the border rule's.
        var sites: [(order: UInt64, surface: Int, left: Int, band: Int)] = []
        let lowest = 1 + Self.rockThickness
        let leftmost = 1 + Self.rockThickness
        let rightmost = width - 1 - Self.rockThickness - Self.widths.lowerBound
        for surface in stride(from: lowest, through: height - 1 - Self.headroom, by: 1) {
            for left in stride(from: leftmost, through: rightmost, by: 1) {
                let shape = Shape(left: left, surface: surface,
                                  width: Self.widths.lowerBound, depth: 1)
                guard let band = band(of: shape, on: terrain, reached: reached, in: grid),
                      distanceToStart(shape.columns, shape.rows) >= safetyRadius else { continue }
                sites.append((hash(left, surface), surface, left, band))
            }
        }
        sites.sort { ($0.order, $0.surface, $0.left) < ($1.order, $1.surface, $1.left) }

        for site in sites where hasRoom(for: .pool, band: site.band, basins: basins) {
            let smallest = Shape(left: site.left, surface: site.surface,
                                 width: Self.widths.lowerBound, depth: 1)
            func fits(_ shape: Shape, _ liquid: Material) -> Bool {
                let overRim = (shape.columns.lowerBound - 1)...(shape.columns.upperBound + 1)
                // Magic liquid turns the corners over its rim as well.
                if liquid == .magicLiquid, terrain.excluded.any(overRim, (site.surface + 1)...(site.surface + 1)) {
                    return false
                }
                return isClear(shape.columns, shape.rows, of: liquid, basins: basins)
                    && distanceToStart(shape.columns, shape.rows) >= radius(of: liquid)
            }
            let eligible = Self.liquids.compactMap { liquid -> (Material, Double)? in
                fits(smallest, liquid) ? (liquid, chance(liquid)) : nil
            }
            // Columns past the grid give the site further independent values.
            guard let liquid = Self.draw(eligible, roll: hash(site.left + width, site.surface)) else { continue }

            let shape = grown(from: smallest, pick: hash(site.left + 2 * width, site.surface)) {
                band(of: $0, on: terrain, reached: reached, in: grid) != nil && fits($0, liquid)
            }
            let depths = Self.outline(width: shape.columns.count, depth: shape.rows.count,
                                      pick: hash(site.left + 3 * width, site.surface))
            var cells: Set<Int> = []
            for (gx, depth) in zip(shape.columns, depths) {
                for gy in (site.surface - depth + 1)...site.surface { cells.insert(gy * width + gx) }
            }
            basins.append(write(liquid, kind: .pool, cells: cells, band: site.band, into: &grid))
        }
    }

    /// How deep each column of a pool is. Either side falls off over a drawn number
    /// of columns, from a sheer wall to a slope over half the pool, and bumps of
    /// three columns rise a row from the bottom.
    static func outline(width: Int, depth: Int, pick: UInt64) -> [Int] {
        let runs = UInt64(width / 2 + 1)
        let leftRun = Int((pick & 0xff) % runs)
        let rightRun = Int((pick >> 8 & 0xff) % runs)
        func side(_ distance: Int, _ run: Int) -> Int {
            distance >= run ? depth : 1 + distance * (depth - 1) / run
        }
        return (0..<width).map { column in
            let bump = (pick >> UInt64(16 + 2 * (column / 3))) & 3 == 0 ? 1 : 0
            return max(1, min(side(column, leftRun), side(width - 1 - column, rightRun)) - bump)
        }
    }

    /// Weight in thousandths, at least one for any positive weight.
    static func units(_ weight: Double) -> UInt64 {
        weight <= 0 ? 0 : max(1, UInt64((weight * 1000).rounded()))
    }

    /// The material whose share of the summed units holds `roll`, in the given
    /// order; nil when no weight is positive.
    static func draw(_ weights: [(Material, Double)], roll: UInt64) -> Material? {
        let total = weights.reduce(0) { $0 + units($1.1) }
        guard total > 0 else { return nil }
        var left = roll % total
        for (material, weight) in weights {
            let share = units(weight)
            if left < share { return material }
            left -= share
        }
        return nil
    }

    private static func isHazard(_ material: Material) -> Bool {
        let properties = material.properties
        return properties.phase == .liquid || properties.isFlammable || material == .gunpowder
            || material == .ice || material == .permafrost || material == .fire
    }

    /// An open cell beside lava, where the lava keeps a flame alight.
    private static func isFlame(in grid: [[Material]], column: Int, row: Int) -> Bool {
        guard grid[row][column] == .empty else { return false }
        return (max(0, row - 1)...min(grid.count - 1, row + 1)).contains { gy in
            (max(0, column - 1)...min(grid[gy].count - 1, column + 1)).contains { grid[gy][$0] == .lava }
        }
    }

    /// A powder with room to move, which may roll or fall into a basin.
    private static func isLoose(in grid: [[Material]], column: Int, row: Int) -> Bool {
        guard row > 0, grid[row][column].properties.phase == .powder else { return false }
        return (max(0, column - 1)...min(grid[row].count - 1, column + 1)).contains {
            let below = grid[row - 1][$0].properties.phase
            return below != .static && below != .powder
        }
    }

    /// The band of a shape that keeps every rule about the terrain, nil when it
    /// breaks one.
    private func band(of shape: Shape, on terrain: Terrain, reached: Marks, in grid: [[Material]]) -> Int? {
        let left = shape.columns.lowerBound
        let right = shape.columns.upperBound
        let surface = shape.rows.upperBound
        let rockColumns = (left - Self.rockThickness)...(right + Self.rockThickness)
        let rockRows = (shape.rows.lowerBound - Self.rockThickness)...surface
        guard rockColumns.lowerBound >= 1, rockColumns.upperBound <= width - 2,
              rockRows.lowerBound >= 1, surface + Self.headroom <= height - 1 else { return nil }
        let above = (surface + 1)...(surface + Self.headroom)
        let margin = margin(shape.columns, shape.rows)
        guard !terrain.notRock.any(rockColumns, rockRows),
              !terrain.notOpen.any(shape.columns, above),
              grid[surface + 1][left - 1].properties.phase != .powder,
              grid[surface + 1][right + 1].properties.phase != .powder,
              !terrain.hazard.any(margin.columns, margin.rows),
              !reached.any((left - 1)...(right + 1), (surface + 1)...(surface + 1)),
              !terrain.excluded.any(rockColumns, rockRows),
              !terrain.excluded.any(shape.columns, above) else { return nil }
        return bands.firstIndex {
            $0.rows.contains(rockRows.lowerBound) && $0.rows.contains(rockRows.upperBound)
        }
    }

    /// The box with the clearance around it.
    private func margin(_ columns: ClosedRange<Int>, _ rows: ClosedRange<Int>)
        -> (columns: ClosedRange<Int>, rows: ClosedRange<Int>) {
        (max(0, columns.lowerBound - Self.clearance)...min(width - 1, columns.upperBound + Self.clearance),
         max(0, rows.lowerBound - Self.clearance)...min(height - 1, rows.upperBound + Self.clearance))
    }

    /// Chebyshev distance from the box to the spawn or the goal.
    private func distanceToStart(_ columns: ClosedRange<Int>, _ rows: ClosedRange<Int>) -> Int {
        func distance(_ point: (Int, Int)) -> Int {
            max(Self.gap(columns, point.0...point.0), Self.gap(rows, point.1...point.1))
        }
        return min(distance(spawn), distance(goal))
    }

    private func radius(of liquid: Material) -> Int {
        Self.harmful.contains(liquid) ? max(safetyRadius, Self.harmfulRadius) : safetyRadius
    }

    /// Steps from one range to the other; zero when they overlap.
    private static func gap(_ first: ClosedRange<Int>, _ second: ClosedRange<Int>) -> Int {
        max(first.lowerBound - second.upperBound, second.lowerBound - first.upperBound, 0)
    }

    /// Whether a band takes another basin of a kind; pools and puddles each have a
    /// limit of their own.
    private func hasRoom(for kind: CaveBasin.Kind, band: Int, basins: [CaveBasin]) -> Bool {
        let limit = kind == .pool ? bands[band].pools : bands[band].puddles
        return basins.count(where: { $0.band == band && $0.kind == kind }) < limit
    }

    /// Whether a box keeps its distance from the basins already placed, one cell
    /// more where either holds lava, for the flames around it.
    private func isClear(_ columns: ClosedRange<Int>, _ rows: ClosedRange<Int>, of liquid: Material,
                         basins: [CaveBasin]) -> Bool {
        basins.allSatisfy { other in
            let flames = liquid == .lava || other.liquid == .lava ? 1 : 0
            return max(Self.gap(columns, other.columns), Self.gap(rows, other.rows)) > Self.clearance + flames
        }
    }

    /// The hashed box, made shallower and then narrower until it fits somewhere over
    /// the smallest box, which is known to fit.
    private func grown(from smallest: Shape, pick: UInt64, fits: (Shape) -> Bool) -> Shape {
        let width = Self.widths.lowerBound + Int(pick % UInt64(Self.widths.count))
        let depth = 1 + Int((pick >> 32) % UInt64(Self.depths.count))
        for narrower in (Self.widths.lowerBound...width).reversed() {
            for shallower in (1...depth).reversed() {
                for shift in 0...(narrower - Self.widths.lowerBound) {
                    let shape = Shape(left: smallest.columns.lowerBound - shift, surface: smallest.rows.upperBound,
                                      width: narrower, depth: shallower)
                    if fits(shape) { return shape }
                }
            }
        }
        return smallest
    }

    /// Keys of the cells around a body of liquid, corners included, up to its
    /// surface row. Magic liquid also turns what lies over that row.
    private func lining(of cells: Set<Int>, for liquid: Material, in grid: [[Material]]) -> Set<Int> {
        let surface = cells.max()! / width
        var lining: Set<Int> = []
        for key in cells {
            for row in (key / width - 1)...min(surface, key / width + 1) {
                for column in (key % width - 1)...(key % width + 1) where !cells.contains(row * width + column) {
                    lining.insert(row * width + column)
                }
            }
            guard liquid == .magicLiquid, key / width == surface else { continue }
            for column in (key % width - 1)...(key % width + 1)
            where MagicLiquidBehavior.turns(grid[surface + 1][column]) {
                lining.insert((surface + 1) * width + column)
            }
        }
        return lining
    }

    private func write(_ liquid: Material, kind: CaveBasin.Kind, cells: Set<Int>, band: Int,
                       into grid: inout [[Material]]) -> CaveBasin {
        let lining = Self.lined.contains(liquid) ? lining(of: cells, for: liquid, in: grid) : []
        for key in cells { grid[key / width][key % width] = liquid }
        for key in lining { grid[key / width][key % width] = .glass }
        let columns = cells.map { $0 % width }, rows = cells.map { $0 / width }
        return CaveBasin(kind: kind, liquid: liquid, band: band, cells: cells,
                         columns: columns.min()!...columns.max()!, rows: rows.min()!...rows.max()!, lining: lining)
    }
}

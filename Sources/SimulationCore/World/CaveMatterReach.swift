/// Which open cells the loose matter of a cave can get to by itself: what falls,
/// flows or slides once the world starts, and what it does where it piles up.
struct CaveMatterReach {
    /// Magic liquid and all that touches it, as keys (`gy * width + gx`).
    let turned: Set<Int>
    private let width: Int
    /// Cells that let matter through: open ones, and those of matter that falls.
    private let isOpen: [Bool]
    private let isEmpty: [Bool]
    /// The clumps of touching cells that start to move: how many cells each has,
    /// and the most of them in one column.
    private var sizes: [Int] = []
    private var heights: [Int] = []

    /// One bit per clump, in `words` words from the cell's start in either array;
    /// the start is -1 where no clump gets.
    private var words = 0
    private var starts: [Int]
    /// The clumps that get to the cell.
    private var clumps: [UInt64] = []
    /// Those and the ones that get to the pile below it.
    private var support: [UInt64] = []
    /// The clumps with a material in them, as the words of one cell. Magic liquid
    /// stands for all that it turns.
    private var holders: [Material: [UInt64]] = [:]
    private var gunpowder: [UInt64]?
    /// The cells that start to move by themselves, as they were found.
    private let isLoose: [Bool]
    /// Cells where matter may rest on a pile, or be on top of a clump that has
    /// just landed.
    private var isPile: [Bool]
    private var isStack: [Bool]
    /// How many cells a pile must fill to reach a cell, as far as counted.
    private var needed: [Int]
    /// Cells of each row to look at again, since something changed there or below.
    private var pending: [[Int]]
    private var isPending: [Bool]

    /// Whether a cell can hold matter that was not there at the start.
    subscript(key: Int) -> Bool { starts[key] >= 0 }

    /// Whether the cell holds matter that does not stay where it is.
    func leaves(_ key: Int) -> Bool { isLoose[key] }

    /// Whether a clump with one of the materials in it can get to a cell.
    func reaches(_ key: Int, anyOf materials: Set<Material>) -> Bool {
        guard starts[key] >= 0 else { return false }
        return materials.contains { material in
            guard let mask = holders[material] else { return false }
            return (0..<words).contains { clumps[starts[key] + $0] & mask[$0] != 0 }
        }
    }

    /// Notes that whatever gets to the cells may carry a liquid on from there.
    mutating func mix(_ liquid: Material, from cells: Set<Int>) {
        for key in cells where starts[key] >= 0 {
            for word in 0..<words {
                holders[liquid, default: [UInt64](repeating: 0, count: words)][word] |= clumps[starts[key] + word]
            }
        }
    }

    /// The world with surroundings at `ambient`: what melts there is as good as
    /// open, since it holds nothing up for long and runs off as water.
    init(in world: [[Material]], ambient: Int16) {
        width = world[0].count
        turned = Self.turned(in: world)
        var grid = world
        var gone = Array(turned)
        for gy in world.indices {
            for (gx, material) in world[gy].enumerated() where material.properties.thermal.melts(at: ambient) {
                gone.append(gy * world[gy].count + gx)
            }
        }
        for key in gone { grid[key / width][key % width] = .empty }
        var moving = Self.moving(in: grid)
        for key in gone { moving[key] = true }
        isLoose = moving
        isEmpty = grid.flatMap { $0.map { $0 == .empty } }
        isOpen = grid.flatMap { $0.map { $0 == .empty || Self.falls($0) } }
        starts = [Int](repeating: -1, count: isOpen.count)
        isPile = [Bool](repeating: false, count: isOpen.count)
        isStack = isPile
        needed = [Int](repeating: 0, count: isOpen.count)
        pending = [[Int]](repeating: [], count: world.count)
        isPending = isPile
        findClumps(moving, in: world)
        // What a pile holds up depends on the matter that gets there, and the
        // other way round: go on until neither changes. The highest row goes
        // first, so that matter gathers before it falls on.
        while let row = pending.lastIndex(where: { !$0.isEmpty }) {
            let keys = pending[row]
            pending[row] = []
            for key in keys {
                isPending[key] = false
                pile(at: key)
                flow(from: key)
            }
        }
    }

    /// Liquids, powders, and the two static materials that fall like powder.
    static func falls(_ material: Material) -> Bool {
        let phase = material.properties.phase
        return phase == .liquid || phase == .powder || material == .ice || material == .permafrost
    }

    private mutating func findClumps(_ moving: [Bool], in world: [[Material]]) {
        var seen = moving.map { !$0 }
        var found: [[Int]] = []
        for first in moving.indices where !seen[first] {
            var clump = [first]
            seen[first] = true
            var next = 0
            var columns: [Int: Int] = [:]
            while next < clump.count {
                let key = clump[next]
                next += 1
                columns[key % width, default: 0] += 1
                for row in [key - width, key, key + width] where row >= 0 && row < moving.count {
                    for other in sides(of: row) where !seen[other] {
                        seen[other] = true
                        clump.append(other)
                    }
                }
            }
            found.append(clump)
            sizes.append(clump.count)
            heights.append(columns.values.max()!)
        }
        words = (found.count + 63) / 64
        for (index, clump) in found.enumerated() {
            let bit: UInt64 = 1 << UInt64(index % 64)
            for key in clump {
                open(key)
                clumps[starts[key] + index / 64] = bit
                look(at: key)
                let material: Material = turned.contains(key) ? .magicLiquid : world[key / width][key % width]
                holders[material, default: [UInt64](repeating: 0, count: words)][index / 64] |= bit
            }
        }
        gunpowder = holders[.gunpowder]
    }

    /// The key with its neighbours in the same row.
    private func sides(of key: Int) -> ClosedRange<Int> {
        let column = key % width
        return (column == 0 ? key : key - 1)...(column == width - 1 ? key : key + 1)
    }

    private mutating func look(at key: Int) {
        guard !isPending[key] else { return }
        isPending[key] = true
        pending[key / width].append(key)
    }

    /// Makes room for the clumps of a cell.
    private mutating func open(_ key: Int) {
        starts[key] = clumps.count
        for _ in 0..<words {
            clumps.append(0)
            support.append(0)
        }
    }

    /// Lets what gets to one cell get to another, all of it or the masked clumps.
    private mutating func pass(from key: Int, to other: Int, only mask: [UInt64]? = nil) {
        guard isOpen[other] else { return }
        let source = starts[key]
        for word in 0..<words {
            let passed = clumps[source + word] & (mask?[word] ?? .max)
            guard passed != 0 else { continue }
            if starts[other] < 0 { open(other) }
            let target = starts[other] + word
            guard passed & ~clumps[target] != 0 else { continue }
            clumps[target] |= passed
            look(at: other)
        }
    }

    /// Lets the matter of a cell move on. It falls, and gunpowder also steps two
    /// cells down, through a floor one cell thick. On a pile it spreads sideways,
    /// and off a pile or a stack it slides down aslant, past a cell beside it as
    /// powder does even when that cell is solid.
    private mutating func flow(from key: Int) {
        guard key >= width else { return }
        pass(from: key, to: key - width)
        if key >= 2 * width, let gunpowder { pass(from: key, to: key - 2 * width, only: gunpowder) }
        guard isPile[key] || isStack[key] else { return }
        for side in sides(of: key) where side != key {
            if isPile[key] { pass(from: key, to: side) }
            pass(from: key, to: side - width)
        }
    }

    /// Finds whether a cell is on a pile or a stack by now.
    private mutating func pile(at key: Int) {
        let start = starts[key]
        var hasGrown = false
        for word in 0..<words {
            var all = support[start + word] | clumps[start + word]
            if key >= width {
                for below in sides(of: key - width) where isEmpty[below] && isPile[below] { all |= support[starts[below] + word] }
            }
            if all != support[start + word] { hasGrown = true }
            support[start + word] = all
        }
        if !isPile[key] {
            if canPile(at: key) {
                isPile[key] = true
                hasGrown = true
                // A stack may stand on it.
                var above = key + width
                while above < isOpen.count, starts[above] >= 0 {
                    look(at: above)
                    guard isEmpty[above] else { break }
                    above += width
                }
            } else if !isStack[key] {
                isStack[key] = canStack(at: key)
            }
        }
        if hasGrown && isPile[key] && isEmpty[key] && key + width < isOpen.count {
            for above in sides(of: key + width) where starts[above] >= 0 { look(at: above) }
        }
    }

    /// Whether the matter that gets there can hold one more cell up at rest. A
    /// pile widens by a column to each side with every row down, so there must be
    /// enough to fill every open cell of that cone.
    private mutating func canPile(at key: Int) -> Bool {
        guard key >= width, isEmpty[key - width] else { return true }
        guard sides(of: key - width).allSatisfy({ !isEmpty[$0] || isPile[$0] }) else { return false }
        var amount = 0
        for word in 0..<words {
            var left = support[starts[key] + word]
            while left != 0 {
                amount += sizes[word * 64 + left.trailingZeroBitCount]
                left &= left - 1
            }
        }
        // Counting on past the amount spares most later counts.
        if needed[key] <= amount { needed[key] = cone(below: key, limit: 2 * amount) }
        return needed[key] <= amount
    }

    /// The open cells a pile up to there fills, or any number above the limit
    /// when there are more.
    private func cone(below key: Int, limit: Int) -> Int {
        var count = 1
        var row = [key - width]
        while !row.isEmpty {
            count += row.count
            guard count <= limit, row[0] >= width else { break }
            var next: [Int] = []
            for cell in row {
                for other in sides(of: cell - width) where isEmpty[other] && other > (next.last ?? -1) { next.append(other) }
            }
            row = next
        }
        return count
    }

    /// Whether a clump that lands there reaches that high before it spreads,
    /// counted from the ground or a pile.
    private func canStack(at key: Int) -> Bool {
        var highest = 0
        for word in 0..<words {
            var left = clumps[starts[key] + word]
            while left != 0 {
                highest = max(highest, heights[word * 64 + left.trailingZeroBitCount])
                left &= left - 1
            }
        }
        var needed = 1
        var below = key - width
        while needed <= highest, below >= 0, isEmpty[below], !isPile[below] {
            needed += 1
            below -= width
        }
        return needed <= highest
    }

    /// What magic liquid turns, rock included, into matter that falls, and the magic
    /// liquid that uses itself up doing so.
    private static func turned(in grid: [[Material]]) -> Set<Int> {
        var turned: Set<Int> = []
        for gy in grid.indices {
            for gx in grid[gy].indices where grid[gy][gx] == .magicLiquid {
                for row in max(0, gy - 1)...min(grid.count - 1, gy + 1) {
                    for column in max(0, gx - 1)...min(grid[gy].count - 1, gx + 1) where MagicLiquidBehavior.turns(grid[row][column]) {
                        turned.insert(row * grid[gy].count + column)
                        turned.insert(gy * grid[gy].count + gx)
                    }
                }
            }
        }
        return turned
    }

    /// Which cells that fall or flow can move at the start, or follow one below,
    /// two below for gunpowder, or, for a liquid, beside them that does.
    private static func moving(in grid: [[Material]]) -> [Bool] {
        let height = grid.count, width = grid[0].count
        var moving = [Bool](repeating: false, count: width * height)
        for gy in 1..<max(1, height) {
            for gx in 0..<width where falls(grid[gy][gx]) {
                moving[gy * width + gx] = canMove(in: grid, column: gx, row: gy)
                    || (max(0, gx - 1)...min(width - 1, gx + 1)).contains { moving[(gy - 1) * width + $0] }
                    || grid[gy][gx] == .gunpowder && gy > 1 && moving[(gy - 2) * width + gx]
            }
            func follow(_ gx: Int, _ leader: Int) {
                if grid[gy][gx].properties.phase == .liquid && moving[gy * width + leader] { moving[gy * width + gx] = true }
            }
            for gx in stride(from: 1, to: width, by: 1) { follow(gx, gx - 1) }
            for gx in stride(from: width - 2, through: 0, by: -1) { follow(gx, gx + 1) }
        }
        return moving
    }

    /// Whether a falling cell above the bottom row has a move of its own. A
    /// liquid goes down or sideways into an open cell, water, acid and blood also
    /// down into oil. Anything else goes down or aslant into an open cell, water
    /// or oil, gunpowder also two cells down, and a powder sideways when two of
    /// its kind press on it. Blood and slime side by side consume each other,
    /// which opens both cells.
    private static func canMove(in grid: [[Material]], column: Int, row: Int) -> Bool {
        let material = grid[row][column]
        let sides = [column - 1, column + 1].filter { $0 >= 0 && $0 < grid[row].count }
        if material == .blood || material == .slime {
            let other: Material = material == .blood ? .slime : .blood
            if sides.contains(where: { grid[row][$0] == other }) || grid[row - 1][column] == other
                || (row + 1 < grid.count && grid[row + 1][column] == other) { return true }
        }
        if material.properties.phase == .liquid {
            let below = grid[row - 1][column]
            return below == .empty || sides.contains { grid[row][$0] == .empty }
                || below == .oil && (material == .water || material == .acid || material == .blood)
        }
        func yields(_ gx: Int, _ gy: Int) -> Bool {
            grid[gy][gx] == .empty || grid[gy][gx] == .water || grid[gy][gx] == .oil
        }
        if ([column] + sides).contains(where: { yields($0, row - 1) }) { return true }
        if material == .gunpowder && row > 1 && yields(column, row - 2) { return true }
        return material.properties.phase == .powder && row + 2 < grid.count
            && grid[row + 1][column] == material && grid[row + 2][column] == material
            && sides.contains { yields($0, row) }
    }
}

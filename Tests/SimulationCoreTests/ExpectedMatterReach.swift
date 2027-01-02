@testable import SimulationCore

/// A set of clumps, one bit for each; the empty set has no words.
private typealias Clumps = [UInt64]

private extension [UInt64] {
    var members: [Int] {
        indices.flatMap { word in
            sequence(first: self[word]) { $0 & ($0 - 1) }.prefix { $0 != 0 }
                .map { word * 64 + $0.trailingZeroBitCount }
        }
    }

    func union(_ other: [UInt64]) -> [UInt64] {
        if isEmpty { return other }
        return other.isEmpty ? self : zip(self, other).map { $0 | $1 }
    }

    func common(_ other: [UInt64]) -> [UInt64] {
        let shared = zip(self, other).map { $0 & $1 }
        return shared.contains { $0 != 0 } ? shared : []
    }
}

/// The cells that matter able to move before the basins can get to, worked out
/// with the rules of `CaveMatterReach` in the other order, lowest row first.
struct ExpectedMatterReach {
    static let turnable: Set<Material> = [.solid, .sand, .water, .oil, .pitch, .fire, .steam]

    /// What magic liquid turns into falling matter, and the magic liquid that
    /// uses itself up on it.
    let turned: Set<Int>
    /// Cells whose matter does not stay where it is, what melts included.
    let movers: Set<Int>
    private let width: Int
    private let isEmpty: [Bool]
    private let isOpen: [Bool]
    /// How many cells each clump of touching movers has, in all and in its
    /// tallest column.
    private var amounts: [Int] = []
    private var heights: [Int] = []
    /// The clumps that get to each cell, and those with all that lie under it.
    private var clumps: [Clumps]
    private var heaps: [Clumps]
    /// The materials in each clump; magic liquid stands for all that it turns.
    private var kinds: [Set<Material>] = []
    /// The clumps with gunpowder in them.
    private var gunpowder: Clumps = []
    private var isPile: [Bool]
    private var isStack: [Bool]
    /// Cells of each row to settle again, since something changed there or below.
    private var staleOfRow: [[Int]]
    private var isStale: [Bool]
    private var arrived: [Int] = []

    func reaches(_ key: Int) -> Bool { !clumps[key].isEmpty }

    /// The materials that can get to a cell, each with all that moves along with it.
    func materials(at key: Int) -> Set<Material> {
        clumps[key].members.reduce(into: []) { $0.formUnion(kinds[$1]) }
    }

    init(in world: [[Material]], ambient: Int16) {
        width = world[0].count
        var grid = world
        var turned: Set<Int> = []
        for gy in world.indices {
            for gx in 0..<width where world[gy][gx] == .magicLiquid {
                for y in gy - 1...gy + 1 where world.indices.contains(y) {
                    for x in gx - 1...gx + 1 where (0..<width).contains(x) && Self.turnable.contains(world[y][x]) {
                        for key in [y * width + x, gy * width + gx] {
                            turned.insert(key)
                            grid[key / width][key % width] = .empty
                        }
                    }
                }
            }
        }
        self.turned = turned
        let melting = world.joined().enumerated().filter { _, material in
            material == .ice && ambient >= ThermalCellState.temperature(celsius: 0)
                || material == .permafrost && ambient >= ThermalCellState.temperature(celsius: 60)
        }.map(\.offset)
        for key in melting { grid[key / width][key % width] = .empty }
        let count = world.count * width
        isEmpty = grid.joined().map { $0 == .empty }
        isOpen = grid.joined().map { $0 == .empty || canFall($0) }
        clumps = Array(repeating: [], count: count)
        heaps = clumps
        isPile = Array(repeating: false, count: count)
        isStack = isPile
        staleOfRow = Array(repeating: [], count: world.count)
        isStale = isPile

        movers = startingMovers(in: grid).union(turned).union(melting)
        var unclumped = movers
        var found: [[Int]] = []
        while let first = unclumped.popFirst() {
            var clump = [first]
            var next = 0
            while next < clump.count {
                for row in [clump[next] - width, clump[next], clump[next] + width] where row >= 0 && row < count {
                    for key in across(row) where unclumped.remove(key) != nil { clump.append(key) }
                }
                next += 1
            }
            found.append(clump)
            amounts.append(clump.count)
            heights.append(Dictionary(grouping: clump) { $0 % width }.values.map(\.count).max()!)
        }
        let materials = Array(world.joined())
        for (index, clump) in found.enumerated() {
            var bit = Clumps(repeating: 0, count: (found.count + 63) / 64)
            bit[index / 64] = 1 << UInt64(index % 64)
            if clump.contains(where: { materials[$0] == .gunpowder }) { gunpowder = gunpowder.union(bit) }
            kinds.append(Set(clump.map { turned.contains($0) ? .magicLiquid : materials[$0] }))
            for key in clump { arrive(bit, at: key) }
        }
        spread()
        while let row = staleOfRow.firstIndex(where: { !$0.isEmpty }) {
            let keys = staleOfRow[row]
            staleOfRow[row] = []
            for key in keys {
                isStale[key] = false
                settle(key)
            }
            spread()
        }
    }

    private mutating func markStale(_ key: Int) {
        guard reaches(key), !isStale[key] else { return }
        isStale[key] = true
        staleOfRow[key / width].append(key)
    }

    private func across(_ key: Int) -> [Int] {
        [key - 1, key, key + 1].filter { $0 >= 0 && $0 / width == key / width }
    }

    private mutating func arrive(_ new: Clumps, at key: Int) {
        let all = clumps[key].union(new)
        guard isOpen[key], all != clumps[key] else { return }
        clumps[key] = all
        markStale(key)
        arrived.append(key)
    }

    /// Down, gunpowder also two cells down, from a pile also sideways and aslant,
    /// from a stack aslant.
    private mutating func spread() {
        while let key = arrived.popLast() {
            guard key >= width else { continue }
            arrive(clumps[key], at: key - width)
            if key >= 2 * width { arrive(clumps[key].common(gunpowder), at: key - 2 * width) }
            guard isPile[key] || isStack[key] else { continue }
            for side in across(key) where side != key {
                if isPile[key] { arrive(clumps[key], at: side) }
                arrive(clumps[key], at: side - width)
            }
        }
    }

    /// Looks whether matter comes to rest at a cell, or lands there in a stack.
    private mutating func settle(_ key: Int) {
        let under = key < width ? [] : across(key - width).filter { isEmpty[$0] }
        let heap = under.filter { isPile[$0] }.reduce(clumps[key]) { $0.union(heaps[$1]) }
        var hasChanged = heap != heaps[key]
        heaps[key] = heap
        if !isPile[key] {
            let isOnGround = key < width || !isEmpty[key - width]
            if isOnGround || under.allSatisfy({ isPile[$0] })
                && fills(key, with: heap.members.reduce(0) { $0 + amounts[$1] }) {
                isPile[key] = true
                hasChanged = true
                arrived.append(key)
                var above = key + width
                while above < isOpen.count, reaches(above) {
                    markStale(above)
                    guard isEmpty[above] else { break }
                    above += width
                }
            } else if !isStack[key] {
                let height = clumps[key].members.map { heights[$0] }.max()!
                var ground = key - width
                while ground >= 0, isEmpty[ground], !isPile[ground], key - ground <= height * width { ground -= width }
                if (key - ground) / width <= height {
                    isStack[key] = true
                    arrived.append(key)
                }
            }
        }
        if hasChanged && key + width < isOpen.count {
            for above in across(key + width) { markStale(above) }
        }
    }

    /// Whether so many cells fill every open one below a cell that a pile up to
    /// there covers, one more to each side with every row down.
    private func fills(_ key: Int, with amount: Int) -> Bool {
        var left = amount - 1
        var layer: Set<Int> = [key - width]
        while !layer.isEmpty, left >= 0 {
            left -= layer.count
            layer = Set(layer.filter { $0 >= width }.flatMap { across($0 - width) }.filter { isEmpty[$0] })
        }
        return left >= 0
    }
}

private func canFall(_ material: Material) -> Bool {
    [.liquid, .powder].contains(material.properties.phase) || material == .ice || material == .permafrost
}

/// Keys of what can move at once, and of what rests on a mover or is liquid
/// beside one.
private func startingMovers(in grid: [[Material]]) -> Set<Int> {
    let height = grid.count, width = grid[0].count
    func holds(_ gx: Int, _ gy: Int, _ materials: [Material]) -> Bool {
        gx >= 0 && gx < width && gy >= 0 && gy < height && materials.contains(grid[gy][gx])
    }
    func startsMoving(_ gx: Int, _ gy: Int) -> Bool {
        let material = grid[gy][gx]
        if material == .blood || material == .slime {
            let other: [Material] = [material == .blood ? .slime : .blood]
            if holds(gx - 1, gy, other) || holds(gx + 1, gy, other)
                || holds(gx, gy - 1, other) || holds(gx, gy + 1, other) { return true }
        }
        if material.properties.phase == .liquid {
            let sinksInto: [Material] = [.water, .acid, .blood].contains(material) ? [.empty, .oil] : [.empty]
            return holds(gx, gy - 1, sinksInto) || holds(gx - 1, gy, [.empty]) || holds(gx + 1, gy, [.empty])
        }
        let yielding: [Material] = [.empty, .water, .oil]
        if (gx - 1...gx + 1).contains(where: { holds($0, gy - 1, yielding) }) { return true }
        if material == .gunpowder && holds(gx, gy - 2, yielding) { return true }
        return material.properties.phase == .powder && holds(gx, gy + 1, [material]) && holds(gx, gy + 2, [material])
            && (holds(gx - 1, gy, yielding) || holds(gx + 1, gy, yielding))
    }

    var movers: Set<Int> = []
    var found: [(gx: Int, gy: Int)] = []
    func add(_ gx: Int, _ gy: Int) {
        if movers.insert(gy * width + gx).inserted { found.append((gx, gy)) }
    }
    for gy in 1..<height {
        for gx in 0..<width where canFall(grid[gy][gx]) && startsMoving(gx, gy) { add(gx, gy) }
    }
    while let (gx, gy) = found.popLast() {
        for x in max(0, gx - 1)...min(width - 1, gx + 1) {
            if gy + 1 < height, canFall(grid[gy + 1][x]) { add(x, gy + 1) }
            if grid[gy][x].properties.phase == .liquid { add(x, gy) }
        }
        if holds(gx, gy + 2, [.gunpowder]) { add(gx, gy + 2) }
    }
    return movers
}

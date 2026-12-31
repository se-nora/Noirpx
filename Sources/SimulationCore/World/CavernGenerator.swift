/// Cavern-first base layout: organic caverns from layered value noise and
/// cellular-automata smoothing, joined only where needed by character-sized
/// connectors. Every open cell it produces lies inside at least one
/// `clearanceWidth` × `clearanceHeight` empty rectangle, and those rectangles
/// form one component under one-cell steps, so the body fits everywhere
/// with a cell of side room and jump headroom, and can get from any cavern to
/// any other. A world under 20 × 38 cells may be too small for one rectangle.
///
/// Pure and deterministic: the only randomness is the coordinate hash passed in
/// by `CaveWorldGenerator`. Materials are placed by the caller afterwards.
struct CavernGenerator {
    /// Minimum horizontal clearance: the body and 1 cell on each side.
    static let clearanceWidth = FixtureCharacter.width + 2
    /// Minimum vertical clearance: the body and 2 cells of headroom.
    static let clearanceHeight = FixtureCharacter.height + 2
    /// Open fraction the layout aims for before materials are placed.
    static let targetOpenness = 0.68

    /// Caverns that cover fewer cells than this are filled instead of connected.
    private static let minimumCavern = 240
    /// Free-floating rock smaller than this is removed.
    private static let minimumRock = 48

    struct Layout {
        /// Row-major open mask.
        var open: [Bool]
        /// Connector cells and ledge standing room; material passes keep them clear.
        var connectorCells: Set<Int>
        /// The ledge standing room alone.
        var ledgeCells: Set<Int>
        /// Segments of the main descents.
        var shafts: [CaveShaft]
        /// Interior cells of `shafts`.
        var shaftCells: Set<Int>
    }

    let width: Int
    let height: Int
    /// Coordinate hash seeded by the world seed.
    let hash: (Int, Int) -> UInt64
    /// Value noise in 0..<1 seeded by the world seed.
    let noise: (Double, Double) -> Double
    /// Per-row openness bias from the biome bands (positive opens the row up).
    let rowBias: [Double]
    /// True when the biome bands are tall enough for a descent.
    let allowsShafts: Bool
    /// First column a descent may use (keeps clear of the spawn template).
    let firstShaftColumn: Int

    func generate() -> Layout {
        let field = noiseField()
        let ranked = field.sorted()

        // Smoothing and opening shrink the caverns by a seed-dependent amount,
        // so raise the noise quantile until the result is open enough.
        var open: [Bool] = []
        for quantile in [0.68, 0.71, 0.74, 0.77, 0.80, 0.83, 0.86] {
            let index = min(ranked.count - 1, Int(Double(ranked.count) * quantile))
            let threshold = ranked[index]
            open = smoothed(field.map { $0 < threshold })
            removeSmallRock(&open)
            open = opened(open)
            let count = open.reduce(0) { $0 + ($1 ? 1 : 0) }
            if Double(count) >= Self.targetOpenness * Double(width * height) { break }
        }

        if !open.contains(true) {
            // Too small for a clearance-sized cavern: carve a central room.
            for gy in (height / 4)..<(3 * height / 4) {
                for gx in (width / 4)..<(3 * width / 4) {
                    open[gy * width + gx] = true
                }
            }
            return Layout(open: open, connectorCells: [], ledgeCells: [], shafts: [], shaftCells: [])
        }

        let shafts = allowsShafts ? placeShafts() : []
        var shaftCells = Set<Int>()
        for shaft in shafts {
            for gy in shaft.interiorTop...shaft.interiorBottom {
                for gx in shaft.interiorLeft...shaft.interiorRight {
                    open[gy * width + gx] = true
                    shaftCells.insert(gy * width + gx)
                }
            }
        }

        let connectors = connect(&open)
        // Ledges come last, so no connector undercuts one. They add rock, so each
        // is checked for the clearance and connection of the caverns around it.
        let ledges = levelLedges(&open, avoiding: shaftCells.union(connectors))
        return Layout(open: open, connectorCells: connectors.union(ledges), ledgeCells: ledges,
                      shafts: shafts, shaftCells: shaftCells)
    }

    // MARK: - Noise

    /// Three scales: large caverns, medium chambers, wall detail. Wider than
    /// tall, so caverns read as galleries with floors.
    private func noiseField() -> [Double] {
        var field = [Double](repeating: 0, count: width * height)
        for gy in 0..<height {
            let y = Double(gy)
            let bias = rowBias[gy]
            for gx in 0..<width {
                let x = Double(gx)
                let large = noise(x / 46.0, y / 30.0)
                let medium = noise(x / 21.0 + 311.0, y / 15.0 + 173.0)
                let detail = noise(x / 8.0 + 743.0, y / 7.0 + 529.0)
                field[gy * width + gx] = large * 0.55 + medium * 0.33 + detail * 0.12 - bias
            }
        }
        return field
    }

    // MARK: - Shaping

    /// Two majority passes; everything outside the interior counts as rock.
    private func smoothed(_ input: [Bool]) -> [Bool] {
        var current = input
        for _ in 0..<2 {
            var next = [Bool](repeating: false, count: width * height)
            for gy in 1..<(height - 1) {
                for gx in 1..<(width - 1) {
                    var count = 0
                    for ny in (gy - 1)...(gy + 1) {
                        for nx in (gx - 1)...(gx + 1) where current[ny * width + nx] { count += 1 }
                    }
                    next[gy * width + gx] = count >= 5
                }
            }
            current = next
        }
        return current
    }

    private func removeSmallRock(_ open: inout [Bool]) {
        for region in Self.regions(width: width, height: height, where: { !open[$0] }) where region.count < Self.minimumRock {
            for key in region { open[key] = true }
        }
    }

    /// Morphological opening: keeps exactly the cells covered by an empty
    /// clearance rectangle inside the border wall.
    private func opened(_ open: [Bool]) -> [Bool] {
        Self.covered(by: corners(open), width: width, height: height)
    }

    /// Lower-left corners at which a clearance rectangle fits inside the border
    /// wall, ascending.
    private func corners(_ open: [Bool]) -> [Int] {
        Self.corners(in: open, width: width, height: height, border: 1)
    }

    /// Lower-left corners at which a clearance rectangle fits in a row-major
    /// mask, at least `border` cells from its edge, ascending.
    private static func corners(in open: [Bool], width: Int, height: Int, border: Int) -> [Int] {
        let cw = clearanceWidth, ch = clearanceHeight
        guard width >= cw + 2 * border, height >= ch + 2 * border else { return [] }
        // Summed-area table of rock cells.
        let stride = width + 1
        var sum = [Int](repeating: 0, count: stride * (height + 1))
        for gy in 0..<height {
            var row = 0
            for gx in 0..<width {
                row += open[gy * width + gx] ? 0 : 1
                sum[(gy + 1) * stride + gx + 1] = sum[gy * stride + gx + 1] + row
            }
        }
        var result: [Int] = []
        for gy in border...(height - border - ch) {
            for gx in border...(width - border - cw) {
                let rock = sum[(gy + ch) * stride + gx + cw] - sum[gy * stride + gx + cw]
                    - sum[(gy + ch) * stride + gx] + sum[gy * stride + gx]
                if rock == 0 { result.append(gy * width + gx) }
            }
        }
        return result
    }

    /// Mask of the cells covered by the clearance rectangles at `corners`. One
    /// pass over a difference table, whatever the size of the rectangle.
    private static func covered(by corners: [Int], width: Int, height: Int) -> [Bool] {
        let stride = width + 1
        var change = [Int](repeating: 0, count: stride * (height + 1))
        for corner in corners {
            let low = (corner / width) * stride + corner % width
            let high = low + clearanceHeight * stride
            change[low] += 1
            change[low + clearanceWidth] -= 1
            change[high] -= 1
            change[high + clearanceWidth] += 1
        }
        var result = [Bool](repeating: false, count: width * height)
        var below = [Int](repeating: 0, count: width)
        for gy in 0..<height {
            var row = 0
            for gx in 0..<width {
                row += change[gy * stride + gx]
                below[gx] += row
                result[gy * width + gx] = below[gx] > 0
            }
        }
        return result
    }

    // MARK: - Ledges

    /// Levels short stretches of cavern floor so the player and wide creatures
    /// have flat ground. A ledge that would cost the cavern clearance or split
    /// it is left out. Returns the standing room above the ledges.
    private func levelLedges(_ open: inout [Bool], avoiding blocked: Set<Int>) -> Set<Int> {
        let ledgeWidth = 9, standing = 6, maxFill = 5
        // Extra height keeps a clearance rectangle above every filled cell.
        let headroom = Self.clearanceHeight + maxFill
        var reserved = Set<Int>()
        guard width > ledgeWidth + 4, height > headroom + maxFill + 4 else { return reserved }
        for gy in (maxFill + 1)..<(height - headroom - 1) {
            for gx in 2..<(width - ledgeWidth - 2) where open[gy * width + gx] && !open[(gy - 1) * width + gx] {
                guard hash(0x1ED6E + gx, gy) % 2 == 0 else { continue }
                var fill: [Int] = []
                var fits = true
                for x in gx..<(gx + ledgeWidth) where fits {
                    for y in gy..<(gy + headroom) {
                        let key = y * width + x
                        if !open[key] || blocked.contains(key) || reserved.contains(key) { fits = false; break }
                    }
                    var y = gy - 1
                    while fits, open[y * width + x] {
                        let key = y * width + x
                        if gy - y > maxFill || blocked.contains(key) || reserved.contains(key) { fits = false; break }
                        fill.append(key)
                        y -= 1
                    }
                }
                guard fits, keepsClearance(open, filling: fill) else { continue }
                for key in fill { open[key] = false }
                for x in gx..<(gx + ledgeWidth) {
                    for y in gy..<(gy + standing) { reserved.insert(y * width + x) }
                }
            }
        }
        return reserved
    }

    /// True when turning the open cells of `fill` into rock leaves every open cell
    /// around it inside an empty clearance rectangle, and still lets a rectangle
    /// step between any two of the positions left that it could step between before.
    private func keepsClearance(_ open: [Bool], filling fill: [Int]) -> Bool {
        guard let first = fill.first else { return true }
        var minX = first % width, maxX = minX, minY = first / width, maxY = minY
        for key in fill {
            minX = min(minX, key % width)
            maxX = max(maxX, key % width)
            minY = min(minY, key / width)
            maxY = max(maxY, key / width)
        }
        // Rectangles that touch the fill reach one rectangle size away from it;
        // twice that also holds a ring of rectangles the fill cannot touch, so a
        // detour that leaves this window starts and ends at positions compared here.
        let reachX = Self.clearanceWidth - 1, reachY = Self.clearanceHeight - 1
        let left = max(0, minX - 2 * reachX), right = min(width - 1, maxX + 2 * reachX)
        let bottom = max(0, minY - 2 * reachY), top = min(height - 1, maxY + 2 * reachY)
        let windowWidth = right - left + 1, windowHeight = top - bottom + 1
        var before: [Bool] = []
        before.reserveCapacity(windowWidth * windowHeight)
        for gy in bottom...top { before += open[(gy * width + left)...(gy * width + right)] }
        var after = before
        for key in fill { after[(key / width - bottom) * windowWidth + key % width - left] = false }

        let remaining = Self.corners(in: after, width: windowWidth, height: windowHeight, border: 0)
        let covered = Self.covered(by: remaining, width: windowWidth, height: windowHeight)
        for gy in max(bottom, minY - reachY)...min(top, maxY + reachY) {
            for gx in max(left, minX - reachX)...min(right, maxX + reachX) {
                let key = (gy - bottom) * windowWidth + gx - left
                if after[key] && !covered[key] { return false }
            }
        }

        var groupBefore = [Int](repeating: -1, count: before.count)
        let previous = Self.corners(in: before, width: windowWidth, height: windowHeight, border: 0)
        let groupsBefore = Self.groups(of: previous, width: windowWidth, height: windowHeight)
        for (index, group) in groupsBefore.enumerated() {
            for corner in group { groupBefore[corner] = index }
        }
        var found = [Bool](repeating: false, count: groupsBefore.count)
        for group in Self.groups(of: remaining, width: windowWidth, height: windowHeight) {
            // One group after lies inside one group before.
            let index = groupBefore[group[0]]
            if found[index] { return false }
            found[index] = true
        }
        return true
    }

    // MARK: - Descents

    /// One or two meandering descents, 3 to 6 cells wider than the clearance,
    /// built from straight segments 32–48 cells tall that overlap by a full
    /// clearance height and always share the clearance width.
    private func placeShafts() -> [CaveShaft] {
        let count = width >= 512 ? 2 : 1
        let lane = (width - 4 - firstShaftColumn) / count
        guard lane >= 24, height >= 40 else { return [] }
        var shafts: [CaveShaft] = []
        for index in 0..<count {
            let salt = 0x5FAF00 + index * 1000
            let shaftWidth = Self.clearanceWidth + 3 + Int(hash(salt + 1, 0) % 4)
            let maxDrift = shaftWidth - Self.clearanceWidth
            let minLeft = firstShaftColumn + index * lane
            let maxLeft = minLeft + lane - shaftWidth - 1
            var left = minLeft + Int(hash(salt + 2, 0) % UInt64(maxLeft - minLeft + 1))
            var bottom = 2
            var segment = 0
            while bottom + 31 <= height - 3 {
                let depth = min(32 + Int(hash(salt + 3, segment) % 17), height - 2 - bottom)
                shafts.append(CaveShaft(interiorLeft: left, interiorRight: left + shaftWidth - 1,
                                        interiorTop: bottom, interiorBottom: bottom + depth - 1))
                bottom += depth - Self.clearanceHeight
                let drift = Int(hash(salt + 4, segment) % UInt64(2 * maxDrift + 1)) - maxDrift
                left = max(minLeft, min(maxLeft, left + drift))
                segment += 1
            }
        }
        return shafts
    }

    // MARK: - Connectivity

    /// Fills negligible caverns and joins the rest until one clearance rectangle
    /// can step to every position at which it fits. Returns carved cells.
    private func connect(_ open: inout [Bool]) -> Set<Int> {
        let all = Self.groups(of: corners(open), width: width, height: height)
        let main = Self.largest(all)
        var counted = [Int](repeating: -1, count: width * height)
        let kept = all.indices.filter { index in
            index == main || coversMinimumCavern(all[index], group: index, counted: &counted)
        }
        open = Self.covered(by: kept.flatMap { all[$0] }, width: width, height: height)

        // Usually one round. A filled cavern can leave a position open that kept
        // ones cover, and a carve can open a new one beside it: those join next.
        // Every round carves, because a route through open positions alone would
        // have made its two ends one group.
        var carved = Set<Int>()
        while true {
            let groups = Self.groups(of: corners(open), width: width, height: height)
            if groups.count <= 1 { return carved }
            carved.formUnion(join(groups, in: &open))
        }
    }

    /// Whether the clearance rectangles of one group cover `minimumCavern` cells.
    /// `counted` holds the last group each cell was counted for.
    private func coversMinimumCavern(_ corners: [Int], group: Int, counted: inout [Int]) -> Bool {
        var count = 0
        for corner in corners {
            for row in 0..<Self.clearanceHeight {
                for key in (corner + row * width)..<(corner + row * width + Self.clearanceWidth)
                where counted[key] != group {
                    counted[key] = group
                    count += 1
                }
            }
            if count >= Self.minimumCavern { return true }
        }
        return false
    }

    /// Index of the longest group, the first of equals.
    private static func largest(_ groups: [[Int]]) -> Int {
        var largest = 0
        for index in groups.indices where groups[index].count > groups[largest].count { largest = index }
        return largest
    }

    /// Joins every group of rectangle corners to the largest one by the shortest
    /// route a clearance rectangle can take. Returns carved cells.
    private func join(_ groups: [[Int]], in open: inout [Bool]) -> Set<Int> {
        let main = Self.largest(groups)
        var joined = [Bool](repeating: false, count: width * height)
        for corner in groups[main] { joined[corner] = true }

        var carved = Set<Int>()
        let maxX = width - 1 - Self.clearanceWidth
        let maxY = height - 1 - Self.clearanceHeight
        for index in groups.indices where index != main {
            var parent = [Int](repeating: -2, count: width * height)
            var queue = groups[index].sorted()
            for key in queue { parent[key] = -1 }
            var head = 0
            var target = -1
            while head < queue.count {
                let key = queue[head]
                head += 1
                if joined[key] { target = key; break }
                let x = key % width, y = key / width
                for (nx, ny) in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]
                where nx >= 1 && nx <= maxX && ny >= 1 && ny <= maxY && parent[ny * width + nx] == -2 {
                    parent[ny * width + nx] = key
                    queue.append(ny * width + nx)
                }
            }
            for key in groups[index] { joined[key] = true }
            var step = target
            while step >= 0 {
                joined[step] = true
                for gy in (step / width)..<(step / width + Self.clearanceHeight) {
                    for gx in (step % width)..<(step % width + Self.clearanceWidth)
                    where !open[gy * width + gx] {
                        open[gy * width + gx] = true
                        carved.insert(gy * width + gx)
                    }
                }
                step = parent[step]
            }
        }
        return carved
    }

    /// The corners split into groups a clearance rectangle can step within, one
    /// cell at a time, in scan order.
    private static func groups(of corners: [Int], width: Int, height: Int) -> [[Int]] {
        var free = [Bool](repeating: false, count: width * height)
        for corner in corners { free[corner] = true }
        return regions(width: width, height: height) { free[$0] }
    }

    /// 4-connected regions of cells matching a predicate, in scan order.
    private static func regions(width: Int, height: Int, where matches: (Int) -> Bool) -> [[Int]] {
        var visited = [Bool](repeating: false, count: width * height)
        var result: [[Int]] = []
        for start in 0..<(width * height) where !visited[start] && matches(start) {
            visited[start] = true
            var region = [start]
            var head = 0
            while head < region.count {
                let key = region[head]
                head += 1
                let x = key % width
                for (next, valid) in [(key + 1, x + 1 < width), (key - 1, x > 0),
                                      (key + width, key + width < width * height), (key - width, key >= width)]
                where valid && !visited[next] && matches(next) {
                    visited[next] = true
                    region.append(next)
                }
            }
            result.append(region)
        }
        return result
    }
}

/// Cavern-first base layout: organic caverns from layered value noise and
/// cellular-automata smoothing, joined only where needed by character-sized
/// connectors. Every open cell it produces lies inside at least one
/// `clearanceWidth` × `clearanceHeight` empty rectangle, so a 5×9 body always
/// fits with a cell of side room and jump headroom.
///
/// Pure and deterministic: the only randomness is the coordinate hash passed in
/// by `CaveWorldGenerator`. Materials are placed by the caller afterwards.
struct CavernGenerator {
    /// Minimum horizontal clearance (5-wide body + 1 cell on each side).
    static let clearanceWidth = 7
    /// Minimum vertical clearance (9-tall body + 2 cells of headroom).
    static let clearanceHeight = 11
    /// Open fraction the layout aims for before materials are placed.
    static let targetOpenness = 0.68

    /// Cave regions smaller than this are filled instead of connected.
    private static let minimumCavern = 240
    /// Free-floating rock smaller than this is removed.
    private static let minimumRock = 48

    struct Layout {
        /// Row-major open mask.
        var open: [Bool]
        /// Connector cells and ledge standing room; material passes keep them clear.
        var connectorCells: Set<Int>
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
            return Layout(open: open, connectorCells: [], shafts: [], shaftCells: [])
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
        // Ledges come last: they only add rock under standing room, so they can
        // neither split a cavern nor end up undercut by a connector.
        let ledges = levelLedges(&open, avoiding: shaftCells.union(connectors))
        return Layout(open: open, connectorCells: connectors.union(ledges), shafts: shafts, shaftCells: shaftCells)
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
        for region in regions(where: { !open[$0] }) where region.count < Self.minimumRock {
            for key in region { open[key] = true }
        }
    }

    /// Morphological opening: keeps exactly the cells covered by an empty
    /// clearance rectangle inside the border wall.
    private func opened(_ open: [Bool]) -> [Bool] {
        let cw = Self.clearanceWidth, ch = Self.clearanceHeight
        var result = [Bool](repeating: false, count: width * height)
        guard width >= cw + 2, height >= ch + 2 else { return result }
        for anchor in anchors(open) {
            for gy in (anchor / width)..<(anchor / width + ch) {
                for gx in (anchor % width)..<(anchor % width + cw) {
                    result[gy * width + gx] = true
                }
            }
        }
        return result
    }

    /// Lower-left corners at which a clearance rectangle fits, ascending.
    private func anchors(_ open: [Bool]) -> [Int] {
        let cw = Self.clearanceWidth, ch = Self.clearanceHeight
        guard width >= cw + 2, height >= ch + 2 else { return [] }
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
        for gy in 1...(height - 1 - ch) {
            for gx in 1...(width - 1 - cw) {
                let rock = sum[(gy + ch) * stride + gx + cw] - sum[gy * stride + gx + cw]
                    - sum[(gy + ch) * stride + gx] + sum[gy * stride + gx]
                if rock == 0 { result.append(gy * width + gx) }
            }
        }
        return result
    }

    // MARK: - Ledges

    /// Levels short stretches of cavern floor so the player and wide creatures
    /// have flat ground. Returns the standing room above the ledges.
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
                guard fits else { continue }
                for key in fill { open[key] = false }
                for x in gx..<(gx + ledgeWidth) {
                    for y in gy..<(gy + standing) { reserved.insert(y * width + x) }
                }
            }
        }
        return reserved
    }

    // MARK: - Descents

    /// One or two meandering descents, 9–12 cells wide, built from straight
    /// segments 32–48 cells tall that overlap by a full clearance height.
    private func placeShafts() -> [CaveShaft] {
        let count = width >= 512 ? 2 : 1
        let lane = (width - 4 - firstShaftColumn) / count
        guard lane >= 24, height >= 40 else { return [] }
        var shafts: [CaveShaft] = []
        for index in 0..<count {
            let salt = 0x5FAF00 + index * 1000
            let shaftWidth = 9 + Int(hash(salt + 1, 0) % 4)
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
                let drift = Int(hash(salt + 4, segment) % 13) - 6
                left = max(minLeft, min(maxLeft, left + drift))
                segment += 1
            }
        }
        return shafts
    }

    // MARK: - Connectivity

    /// Fills negligible caverns and joins the rest to the largest one by the
    /// shortest route a clearance rectangle can take. Returns carved cells.
    private func connect(_ open: inout [Bool]) -> Set<Int> {
        let all = regions(where: { open[$0] })
        var main = 0
        for index in all.indices where all[index].count > all[main].count { main = index }

        for (index, region) in all.enumerated() where index != main && region.count < Self.minimumCavern {
            for key in region { open[key] = false }
        }

        var owner = [Int](repeating: -1, count: width * height)
        for (index, region) in all.enumerated() where index == main || region.count >= Self.minimumCavern {
            for key in region { owner[key] = index }
        }
        var starts: [Int: [Int]] = [:]
        var joined = [Bool](repeating: false, count: width * height)
        for anchor in anchors(open) {
            let region = owner[anchor]
            if region == main { joined[anchor] = true } else { starts[region, default: []].append(anchor) }
        }

        var carved = Set<Int>()
        let maxX = width - 1 - Self.clearanceWidth
        let maxY = height - 1 - Self.clearanceHeight
        for region in starts.keys.sorted() {
            var parent = [Int](repeating: -2, count: width * height)
            var queue = starts[region]!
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
            for key in starts[region]! { joined[key] = true }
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

    /// 4-connected regions of cells matching a predicate, in scan order.
    private func regions(where matches: (Int) -> Bool) -> [[Int]] {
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

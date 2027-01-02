/// A dip the cave already has in its floor, up to a level surface: every open cell
/// that a liquid poured in there would fill.
struct CaveHollow {
    /// Keys (`gy * width + gx`).
    let cells: Set<Int>
    let columns: ClosedRange<Int>
    /// The upper bound is the surface row.
    let rows: ClosedRange<Int>

    /// The leftmost cell of every stretch of open cells with nothing open below it,
    /// where a hollow starts.
    static func bottoms(in grid: [[Material]]) -> [Int] {
        let width = grid[0].count
        var bottoms: [Int] = []
        for gy in 1..<grid.count {
            var gx = 0
            while gx < width {
                guard grid[gy][gx] == .empty else { gx += 1; continue }
                let first = gx
                var isClosed = true
                while gx < width, grid[gy][gx] == .empty {
                    if grid[gy - 1][gx] == .empty { isClosed = false }
                    gx += 1
                }
                if isClosed { bottoms.append(gy * width + first) }
            }
        }
        return bottoms
    }

    /// The hollow over a bottom at every surface, the lowest first, no deeper than
    /// that and off the edge of the grid. A surface at which it joins a hollow with a
    /// lower bottom, or one farther left in the same row, belongs to that bottom.
    static func levels(over bottom: Int, in grid: [[Material]], deepest: Int) -> [CaveHollow] {
        let width = grid[0].count, lowest = bottom / width
        guard lowest > 1 else { return [] }
        var levels: [CaveHollow] = []
        var cells: Set<Int> = []
        var left = bottom % width, right = left
        // Open cells right over the surface, where the next level goes on.
        var over = [bottom]
        for surface in lowest..<min(grid.count - 1, lowest + deepest) {
            var open = over.filter { cells.insert($0).inserted }
            over = []
            while let key = open.popLast() {
                let column = key % width
                left = min(left, column)
                right = max(right, column)
                guard key >= bottom, left > 1, right < width - 2 else { return levels }
                for next in [key - 1, key + 1, key - width, key + width] where grid[next / width][next % width] == .empty {
                    if next / width > surface {
                        over.append(next)
                    } else if cells.insert(next).inserted {
                        open.append(next)
                    }
                }
            }
            levels.append(CaveHollow(cells: cells, columns: left...right, rows: lowest...surface))
        }
        return levels
    }
}

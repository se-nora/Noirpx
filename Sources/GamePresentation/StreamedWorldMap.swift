import SimulationCore

/// Explored area of a streamed run (`StreamedWorld.worldCells`, 16,384 x 32,768
/// cells) as one bit per 16 x 16 cell block: 1,024 columns x 2,048 rows packed
/// into 32,768 `UInt64` words, allocated once and never resized, so the map
/// retains about 256 KiB however far the run goes (`retainedByteCap` bounds it).
/// Row 0 is the world's top block row (y -1...-16); a row's 16 words hold its
/// columns left to right, bit `column % 64` of word `column / 64`. Built from
/// the cells the player has seen (`reveal`), never from the world itself.
public struct StreamedWorldMap: Equatable, Sendable {
    /// World cells per block edge.
    public static let blockSize = 16
    public static let columns = 1_024
    public static let rows = 2_048
    public static let wordsPerRow = 16
    /// Upper bound on `retainedBytes`.
    public static let retainedByteCap = 524_288
    /// The streamed world's cells, as camera bounds.
    public static let worldCells = FixtureViewport.CellRange(
        x: StreamedWorld.worldCells.minX...StreamedWorld.worldCells.maxX,
        y: StreamedWorld.worldCells.minY...StreamedWorld.worldCells.maxY
    )

    /// The run's start cell.
    public let spawn: CellPosition
    /// One bit per block, `wordsPerRow` words per row; `rows * wordsPerRow` words.
    public private(set) var explored: [UInt64]

    public init(spawn: CellPosition) {
        self.spawn = spawn
        explored = [UInt64](repeating: 0, count: Self.rows * Self.wordsPerRow)
    }

    /// Depth below the world's top edge: 0 at y = -1.
    public static func depth(forWorldY y: Int) -> Int {
        -1 - y
    }

    /// Block column of world column `x`, clamped into the world.
    public static func column(forWorldX x: Int) -> Int {
        min(max(x, worldCells.x.lowerBound), worldCells.x.upperBound) / blockSize
    }

    /// Block row of world row `y` (0 = top), clamped into the world.
    public static func row(forWorldY y: Int) -> Int {
        (-1 - min(max(y, worldCells.y.lowerBound), worldCells.y.upperBound)) / blockSize
    }

    /// The cells a renderer shows for a `columns` x `rows` camera centered on
    /// `center`, with the center clamped to `worldBounds` the way the renderer
    /// clamps its viewport (`FixtureViewport.init`) with a zero safe-area inset,
    /// so the map reveals what the screen shows. The renderer's clamp also runs
    /// past a world edge by the safe-area inset, so near an edge the screen may
    /// show up to that many band rows or columns holding no world cells, and
    /// the revealed cells differ from the drawn ones by at most that many rows
    /// or columns. Nil when no viewport can be built.
    public static func visibleCells(center: CellPosition, columns: Int, rows: Int,
                                    worldBounds: FixtureViewport.CellRange) -> FixtureViewport.CellRange? {
        FixtureViewport(drawableWidth: Double(columns), drawableHeight: Double(rows), center: center,
                        longEdgeCells: max(columns, rows), worldBounds: worldBounds)?.visibleCellRange
    }

    public func isExplored(column: Int, row: Int) -> Bool {
        guard (0..<Self.columns).contains(column), (0..<Self.rows).contains(row) else { return false }
        return explored[row * Self.wordsPerRow + column / 64] & (1 << UInt64(column % 64)) != 0
    }

    /// Number of explored blocks.
    public var exploredCount: Int {
        explored.reduce(0) { $0 + $1.nonzeroBitCount }
    }

    /// Bytes this map keeps alive: the word buffer's capacity plus the value itself.
    public var retainedBytes: Int {
        explored.capacity * MemoryLayout<UInt64>.stride + MemoryLayout<Self>.size
    }

    /// Marks every block that `cells` overlaps inside the world as explored;
    /// cells outside the world are ignored. A word is written only when the
    /// mask adds a bit to it.
    public mutating func reveal(_ cells: FixtureViewport.CellRange) {
        let minX = max(cells.x.lowerBound, Self.worldCells.x.lowerBound)
        let maxX = min(cells.x.upperBound, Self.worldCells.x.upperBound)
        let minY = max(cells.y.lowerBound, Self.worldCells.y.lowerBound)
        let maxY = min(cells.y.upperBound, Self.worldCells.y.upperBound)
        guard minX <= maxX, minY <= maxY else { return }
        let firstColumn = Self.column(forWorldX: minX)
        let lastColumn = Self.column(forWorldX: maxX)
        let firstWord = firstColumn / 64
        let lastWord = lastColumn / 64
        for row in Self.row(forWorldY: maxY)...Self.row(forWorldY: minY) {
            let rowStart = row * Self.wordsPerRow
            for word in firstWord...lastWord {
                let mask = Self.mask(from: max(firstColumn, word * 64) - word * 64,
                                     through: min(lastColumn, word * 64 + 63) - word * 64)
                let index = rowStart + word
                if explored[index] | mask != explored[index] {
                    explored[index] |= mask
                }
            }
        }
    }

    /// Bits `low...high` (0...63) set.
    static func mask(from low: Int, through high: Int) -> UInt64 {
        (UInt64.max >> UInt64(63 - (high - low))) << UInt64(low)
    }
}

/// Owns the streamed map across bundles: one map per run generation, so a
/// restart or new run (a new `runGeneration`, even with the same seed and
/// start) starts an empty map. After `reset`, bundles of the retired
/// generation or older are ignored, so a late bundle cannot bring back a
/// cleared map; `runGeneration` only grows.
public struct StreamedWorldMapTracker: Equatable, Sendable {
    public private(set) var map: StreamedWorldMap?
    public private(set) var generation: UInt64?
    public private(set) var retiredGeneration: UInt64?

    public init() {}

    /// Applies one streamed bundle: replaces the map when the generation
    /// changed, then reveals `visibleCells` in place.
    public mutating func update(runGeneration: UInt64, spawn: CellPosition,
                                visibleCells: FixtureViewport.CellRange?) {
        if let retiredGeneration, runGeneration <= retiredGeneration { return }
        if map == nil || generation != runGeneration {
            map = StreamedWorldMap(spawn: spawn)
            generation = runGeneration
        }
        if let visibleCells {
            map?.reveal(visibleCells)
        }
    }

    /// Drops the map (leaving the streamed run) and retires its generation.
    public mutating func reset() {
        retiredGeneration = generation ?? retiredGeneration
        map = nil
        generation = nil
    }
}

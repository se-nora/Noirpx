/// Coarse tile view of a cell rectangle. Tiles are classified on first use and
/// cached for 64 to 127 ticks; cells outside the rectangle are never read.
struct NavigationGrid: Sendable {
    static let tileEdge = 8
    /// A tile with fewer non-blocking cells than this is a wall.
    static let minimumOpenCells = 24
    /// Shortest time a tile class is cached. Each tile adds `index & (lifetime
    /// - 1)`, so the lifetime must be a power of two and the longest is 127
    /// ticks, about 2 s at 60 ticks per second.
    static let classificationLifetimeTicks = 64
    private static let classificationJitterMask = classificationLifetimeTicks - 1
    private static let cellsPerTile = tileEdge * tileEdge
    private static let maximumBlockingCells = cellsPerTile - minimumOpenCells
    private static let neverClassified = UInt64.max

    let origin: CellPosition
    let tilesWide: Int
    let tilesHigh: Int
    private var terrain: [PathTerrainClass]
    private var classifiedTick: [UInt64]

    var tileCount: Int { tilesWide * tilesHigh }

    init(origin: CellPosition, cellWidth: Int, cellHeight: Int) {
        precondition(origin.x.isMultiple(of: Self.tileEdge) && origin.y.isMultiple(of: Self.tileEdge),
                     "navigation origin must be tile aligned")
        precondition(cellWidth > 0 && cellHeight > 0
                     && cellWidth.isMultiple(of: Self.tileEdge) && cellHeight.isMultiple(of: Self.tileEdge),
                     "navigation size must be a positive number of whole tiles")
        self.origin = origin
        tilesWide = cellWidth / Self.tileEdge
        tilesHigh = cellHeight / Self.tileEdge
        let count = tilesWide * tilesHigh
        // Heap keys hold the tile index in 24 bits; path costs (at most 14140
        // per step) are stored in 32 bits.
        precondition(count < 1 << 24 && count < Int(Int32.max) / 14140, "navigation region too large")
        terrain = [PathTerrainClass](repeating: .open, count: count)
        classifiedTick = [UInt64](repeating: Self.neverClassified, count: count)
    }

    /// Index of the tile holding `cell`, or nil outside the region.
    func tileIndex(containing cell: CellPosition) -> Int? {
        let x = cell.x - origin.x
        let y = cell.y - origin.y
        guard x >= 0, y >= 0, x < tilesWide * Self.tileEdge, y < tilesHigh * Self.tileEdge else {
            return nil
        }
        return y / Self.tileEdge * tilesWide + x / Self.tileEdge
    }

    func tileCenter(_ index: Int) -> CellPosition {
        let corner = tileCorner(index)
        return CellPosition(x: corner.x + Self.tileEdge / 2, y: corner.y + Self.tileEdge / 2)
    }

    /// Class of a tile. The lifetime varies with the tile index so that tiles
    /// first read on one tick do not all expire on the same later tick.
    mutating func terrain(ofTile index: Int, tick: UInt64,
                          materialAt: (CellPosition) -> Material) -> PathTerrainClass {
        let classified = classifiedTick[index]
        if classified != Self.neverClassified,
           tick < classified + UInt64(Self.classificationLifetimeTicks + (index & Self.classificationJitterMask)) {
            return terrain[index]
        }
        let value = classify(tile: index, materialAt: materialAt)
        terrain[index] = value
        classifiedTick[index] = tick
        return value
    }

    private func tileCorner(_ index: Int) -> CellPosition {
        CellPosition(x: origin.x + index % tilesWide * Self.tileEdge,
                     y: origin.y + index / tilesWide * Self.tileEdge)
    }

    private func classify(tile index: Int, materialAt: (CellPosition) -> Material) -> PathTerrainClass {
        let corner = tileCorner(index)
        var blocking = 0
        var remaining = Self.cellsPerTile
        var worstOpen = PathTerrainClass.open
        for y in corner.y..<corner.y + Self.tileEdge {
            for x in corner.x..<corner.x + Self.tileEdge {
                let cell = PathTerrainClass(materialAt(CellPosition(x: x, y: y)))
                remaining -= 1
                if cell == .blocking {
                    blocking += 1
                    if blocking > Self.maximumBlockingCells { return .blocking }
                } else {
                    worstOpen = max(worstOpen, cell)
                }
                // Nothing left to read can change the class.
                if worstOpen == .damaging && blocking + remaining <= Self.maximumBlockingCells {
                    return .damaging
                }
            }
        }
        return worstOpen
    }
}

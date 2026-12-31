/// The boss arena stamped into a cave level: a fixed template in
/// indestructible wall whose door is the only opening. The origin is the world
/// cell at the bottom left of the outer rect, and all geometry derives from it.
/// Template coordinates are `u` right and `v` up with the door on the left;
/// `mirrored` flips `u`, which puts the door on the right.
public struct BossArena: Equatable, Sendable {
    /// Outer size in cells, walls included.
    public static let width = 104
    public static let height = 56
    /// Smallest world that gets an arena.
    public static let minimumWorldWidth = 1024
    public static let minimumWorldHeight = 512
    /// Boss body size in cells; `bossHome` is this body's bottom-left cell.
    public static let bossBodyWidth = 17
    public static let bossBodyHeight = 13
    /// Body side in cells of a summoned creature; every add spot is such a
    /// body's bottom-left cell.
    public static let addBodySide = 3

    static let wallThickness = 3
    /// Feet row of the main floor, which is also the door's sill.
    static let mainFloorRow = 9
    private static let stepFloorRow = 6
    private static let stepColumn = 83
    private static let exitWellColumn = 89
    /// The body and 3 rows of headroom.
    static let doorHeight = FixtureCharacter.height + 3
    private static let interiorColumns = wallThickness..<(width - wallThickness)
    private static let interiorRows = wallThickness..<(height - wallThickness)

    /// World column of the outer rect's left edge.
    public let originX: Int
    /// World row of the outer rect's bottom edge.
    public let originY: Int
    public let mirrored: Bool

    public init(originX: Int, originY: Int, mirrored: Bool) {
        self.originX = originX
        self.originY = originY
        self.mirrored = mirrored
    }

    /// Every arena cell, walls included.
    public var outerRect: CellRect {
        worldRect(columns: 0..<Self.width, rows: 0..<Self.height)
    }

    /// The box inside the wall ring; its bottom rows hold the raised floors.
    var interiorRect: CellRect {
        worldRect(columns: Self.interiorColumns, rows: Self.interiorRows)
    }

    /// The cells of the door, bottom row first, each row left to right.
    public var doorCells: [CellPosition] {
        let door = worldRect(columns: 0..<Self.wallThickness,
                             rows: Self.mainFloorRow..<(Self.mainFloorRow + Self.doorHeight))
        return (door.minY...door.maxY).flatMap { y in
            (door.minX...door.maxX).map { CellPosition(x: $0, y: y) }
        }
    }

    /// The material the template puts at a world cell; nil outside the arena.
    /// The door is open (`.empty`).
    public func material(at position: CellPosition) -> Material? {
        guard outerRect.contains(position) else { return nil }
        let column = templateColumn(position.x)
        let row = position.y - originY
        if column < Self.wallThickness, row >= Self.mainFloorRow, row < Self.mainFloorRow + Self.doorHeight {
            return .empty
        }
        guard Self.interiorColumns.contains(column), Self.interiorRows.contains(row),
              row >= Self.feetRow(column: column) else { return .sanctuaryWall }
        return .empty
    }

    /// True when a whole character body with this bottom-left cell stands in
    /// the interior, clear of the walls, the floor, and the door.
    public func containsBody(origin: CellPosition) -> Bool {
        let bottom = origin.y - originY
        guard bottom + FixtureCharacter.height <= Self.interiorRows.upperBound else { return false }
        return (origin.x..<(origin.x + FixtureCharacter.width)).allSatisfy { x in
            let column = templateColumn(x)
            return Self.interiorColumns.contains(column) && bottom >= Self.feetRow(column: column)
        }
    }

    /// Bottom-left cell of the boss body at rest: right above the head of a
    /// character standing on the main floor, without a gap. A higher boss leaves
    /// too little room under the roof, where the fire of a firebolt fight builds
    /// up by about a row per shot and then stops the later shots.
    public var bossHome: CellPosition {
        bodyOrigin(column: 43, row: Self.mainFloorRow + FixtureCharacter.height, bodyWidth: Self.bossBodyWidth)
    }

    /// Bottom-left cells of the summoned bodies, in the order they are used.
    public var addSpots: [CellPosition] {
        [20, 76, 36, 60].map {
            bodyOrigin(column: $0, row: Self.mainFloorRow, bodyWidth: Self.addBodySide)
        }
    }

    /// The cell where the reward appears.
    public var rewardPosition: CellPosition {
        bodyOrigin(column: 52, row: Self.mainFloorRow, bodyWidth: 1)
    }

    /// World cell at the bottom left of a body whose leftmost template column
    /// is `column`. Mirroring turns the body's right edge into its left one.
    func bodyOrigin(column: Int, row: Int, bodyWidth: Int) -> CellPosition {
        let rect = worldRect(columns: column..<(column + bodyWidth), rows: row..<(row + 1))
        return CellPosition(x: rect.minX, y: rect.minY)
    }

    /// The lowest open row of an interior column.
    private static func feetRow(column: Int) -> Int {
        if column < stepColumn { return mainFloorRow }
        return column < exitWellColumn ? stepFloorRow : wallThickness
    }

    private func templateColumn(_ x: Int) -> Int {
        mirrored ? Self.width - 1 - (x - originX) : x - originX
    }

    private func worldRect(columns: Range<Int>, rows: Range<Int>) -> CellRect {
        let left = mirrored ? Self.width - columns.upperBound : columns.lowerBound
        return CellRect(minX: originX + left, minY: originY + rows.lowerBound,
                        maxX: originX + left + columns.count - 1, maxY: originY + rows.upperBound - 1)
    }
}

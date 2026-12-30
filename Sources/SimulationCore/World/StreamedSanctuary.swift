/// A sanctuary room on a band boundary of the streamed world: a shell of
/// `.sanctuaryWall` around a hall over an undercroft, which the guide
/// corridor enters through the ceiling and leaves through the undercroft
/// floor. The hall floor's only opening, the exit hole, lies 56 columns from
/// the center on the side away from the undercroft floor's opening, so the
/// way down drops through the hole and crosses the undercroft to the
/// corridor.
///
/// Rows by depth below the crossing depth `dc` (y = -1 - depth):
/// - dc - 34 ... dc - 31: ceiling, open on the guide corridor's cells.
/// - dc - 30 ... dc + 9: hall, empty.
/// - dc + 10 ... dc + 13: hall floor, open on `exitX - 6 ... exitX + 6`.
/// - dc + 14 ... dc + 31: undercroft, empty: the planned body and 2 rows of
///   headroom.
/// - dc + 32 ... dc + 35: undercroft floor, open on the guide corridor's cells.
///
/// Columns `centerX - 76 ... centerX - 73` and `centerX + 73 ... centerX + 76`
/// are shell on every row.
public struct StreamedSanctuary: Equatable, Sendable {
    /// Room index: boundary k holds room k - 1.
    public let index: Int
    /// `dc`: the first depth at or below the band boundary at the corridor.
    public let crossingDepth: Int
    /// The corridor center at `crossingDepth`.
    public let centerX: Int
    /// Center column of the hall floor's exit hole.
    public let exitX: Int
    /// The corridor center at `crossingDepth + 32`, where the corridor leaves
    /// the undercroft.
    public let undercroftExitX: Int
    /// Shell and interior: x `centerX - 76 ... centerX + 76`, depths
    /// `crossingDepth - 34 ... crossingDepth + 35`.
    public let outer: CellRect
    /// Hall, floors and undercroft inside the side walls: x
    /// `centerX - 72 ... centerX + 72`, depths
    /// `crossingDepth - 30 ... crossingDepth + 31`.
    public let interior: CellRect
    /// Top row (y) of the hall floor, depth `crossingDepth + 10`.
    public let hallFloorTopY: Int
    /// Top row (y) of the undercroft floor, depth `crossingDepth + 32`.
    public let undercroftFloorTopY: Int

    static let outerHalfWidth = 76
    static let interiorHalfWidth = 72
    static let exitOffset = 56
    static let exitHalfWidth = 6
    /// Depth offsets from `crossingDepth`.
    static let ceilingRows = -34 ... -31
    static let hallFloorRows = 10...13
    /// The undercroft between the floors holds the planned body and 2 rows of
    /// headroom, so a loose cell on its floor does not stop her.
    static let undercroftFloorRows = undercroftExitOffset...(undercroftExitOffset + 3)
    /// Rows from the crossing depth to the row the undercroft exit column is
    /// taken at: the top row of the undercroft floor.
    static let undercroftExitOffset = hallFloorRows.upperBound + 1 + PlannedBody.height + 2

    /// The room for crossing depth `dc`, from the corridor centers at the
    /// crossing and at the undercroft floor.
    init(index: Int, crossingDepth dc: Int, centerX cx: Int, undercroftExitX cxB: Int) {
        let side = cxB >= cx ? 1 : -1
        self.index = index
        crossingDepth = dc
        centerX = cx
        exitX = cx - Self.exitOffset * side
        undercroftExitX = cxB
        func y(_ row: Int) -> Int { -1 - (dc + row) }
        outer = CellRect(minX: cx - Self.outerHalfWidth, minY: y(Self.undercroftFloorRows.upperBound),
                         maxX: cx + Self.outerHalfWidth, maxY: y(Self.ceilingRows.lowerBound))
        interior = CellRect(minX: cx - Self.interiorHalfWidth, minY: y(Self.undercroftFloorRows.lowerBound - 1),
                            maxX: cx + Self.interiorHalfWidth, maxY: y(Self.ceilingRows.upperBound + 1))
        hallFloorTopY = y(Self.hallFloorRows.lowerBound)
        undercroftFloorTopY = y(Self.undercroftFloorRows.lowerBound)
    }

    /// `outer` grown by `StreamedWorldGenerator.pocketClearance`: no pocket
    /// lies in it.
    var pocketExclusion: CellRect {
        let clearance = StreamedWorldGenerator.pocketClearance
        return CellRect(minX: outer.minX - clearance, minY: outer.minY - clearance,
                        maxX: outer.maxX + clearance, maxY: outer.maxY + clearance)
    }

    /// The generated material of a cell in `outer` at `depth`, where the
    /// corridor center is `corridorX`: shell or empty.
    func material(atX x: Int, depth: Int, corridorX: Int) -> Material {
        if abs(x - centerX) > Self.interiorHalfWidth { return .sanctuaryWall }
        let row = depth - crossingDepth
        if Self.ceilingRows.contains(row) || Self.undercroftFloorRows.contains(row) {
            return abs(x - corridorX) <= StreamedWorldGenerator.corridorHalfWidth ? .empty : .sanctuaryWall
        }
        if Self.hallFloorRows.contains(row) {
            return abs(x - exitX) <= Self.exitHalfWidth ? .empty : .sanctuaryWall
        }
        return .empty
    }
}

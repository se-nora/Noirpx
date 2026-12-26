/// A request to throw surface cells of a rectangle into the air on the next
/// tick (`Simulation.queueMaterialThrow`). Every thrown cell leaves the grid as
/// one debris particle that carries its material back into one cell.
public struct MaterialThrow: Equatable, Sendable {
    /// The cells looked at, by row from the bottom, then by column from the left.
    public var cells: CellRect
    /// Q8 velocity every thrown cell gets before its jitter. The sign of `x`
    /// is the outward direction, in which the jitter points too.
    public var impulse: FixedPoint
    /// Most cells this throw takes.
    public var cellLimit: Int
    public var matter: ThrownMatter

    public init(cells: CellRect, impulse: FixedPoint, cellLimit: Int, matter: ThrownMatter) {
        self.cells = cells
        self.impulse = impulse
        self.cellLimit = cellLimit
        self.matter = matter
    }

    /// Whether impulse, cell limit and rectangle size are within the limits of
    /// a throw. Where the rectangle lies is not checked.
    var isWithinLimits: Bool {
        -maxThrowImpulseX...maxThrowImpulseX ~= impulse.x
            && 0...maxThrowImpulseY ~= impulse.y
            && 1...maxLiveThrownDebris ~= cellLimit
            && cells.maxX - cells.minX < maxThrowRectSide
            && cells.maxY - cells.minY < maxThrowRectSide
    }
}

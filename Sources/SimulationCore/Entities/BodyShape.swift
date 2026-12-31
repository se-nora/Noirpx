/// The cells a body covers, asked cell by cell without building a collection
/// of them: per-tick code tests bodies this way, so its cost in memory does
/// not grow with the size of a body.
public enum BodyShape: Equatable, Sendable {
    /// No cell.
    case empty
    /// Every cell of a rectangle: the character and most creatures.
    case box(CellRect)
    /// One cell per segment: worms.
    case segments([Creature.WormSegment])

    public func contains(_ cell: CellPosition) -> Bool {
        switch self {
        case .empty: return false
        case .box(let rect): return rect.contains(cell)
        case .segments(let segments): return segments.contains { $0.position == cell }
        }
    }
}

/// Worm segment for serialization.
public struct WormSegmentSaveState: Equatable, Sendable {
    public let position: CellPosition

    public init(position: CellPosition) {
        self.position = position
    }
}

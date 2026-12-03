/// Worm segment for serialization.
public struct WormSegmentSaveState: Equatable, Sendable {
    public let position: CellPosition
    public let contactDamage: Int

    public init(position: CellPosition, contactDamage: Int) {
        self.position = position
        self.contactDamage = contactDamage
    }
}

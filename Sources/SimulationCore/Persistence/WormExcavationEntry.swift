/// Equatable wrapper for worm excavation entries.
public struct WormExcavationEntry: Equatable, Sendable {
    public let creatureId: UInt64
    public let count: Int

    public init(creatureId: UInt64, count: Int) {
        self.creatureId = creatureId
        self.count = count
    }
}

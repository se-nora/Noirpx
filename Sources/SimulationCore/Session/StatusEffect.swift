/// A single active status effect on a creature or the player.
public struct StatusEffect: Equatable, Sendable {
    public let status: CreatureStatus
    public var remainingTicks: Int
    public let source: StatusSource
    /// Strength of burning and poisoned; unused otherwise. Creature health per
    /// tick on a creature, hit points per second on the player.
    public let potency: Int

    public init(status: CreatureStatus, remainingTicks: Int, source: StatusSource, potency: Int) {
        self.status = status
        self.remainingTicks = remainingTicks
        self.source = source
        self.potency = potency
    }
}
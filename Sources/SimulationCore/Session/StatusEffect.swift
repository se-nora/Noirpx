/// A single active status effect on a creature.
public struct StatusEffect: Equatable, Sendable {
    public let status: CreatureStatus
    public var remainingTicks: Int
    public let source: StatusSource
    public let potency: Int          // damage/tick for burning/poisoned; unused otherwise

    public init(status: CreatureStatus, remainingTicks: Int, source: StatusSource, potency: Int) {
        self.status = status
        self.remainingTicks = remainingTicks
        self.source = source
        self.potency = potency
    }
}
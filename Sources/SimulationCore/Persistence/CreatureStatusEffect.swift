/// Status effect for serialization.
public struct CreatureStatusEffect: Equatable, Sendable {
    public let status: CreatureStatus
    public let remainingTicks: Int
    public let source: StatusSource
    public let potency: Int

    public init(status: CreatureStatus, remainingTicks: Int, source: StatusSource, potency: Int) {
        self.status = status
        self.remainingTicks = remainingTicks
        self.source = source
        self.potency = potency
    }
}

/// Spell state for serialization (blueprint ID + runtime cooldown).
public struct SpellSaveState: Equatable, Sendable {
    public let blueprintId: String
    public let cooldownRemaining: UInt16
    public let modifierApplied: Bool

    public init(
        blueprintId: String,
        cooldownRemaining: UInt16,
        modifierApplied: Bool
    ) {
        self.blueprintId = blueprintId
        self.cooldownRemaining = cooldownRemaining
        self.modifierApplied = modifierApplied
    }
}

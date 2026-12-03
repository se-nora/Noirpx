/// Spell state for serialization (blueprint ID + runtime cooldown/mana).
public struct SpellSaveState: Equatable, Sendable {
    public let blueprintId: String
    public let cooldownRemaining: UInt16
    public let manaReserved: UInt8
    public let modifierApplied: Bool

    public init(
        blueprintId: String,
        cooldownRemaining: UInt16,
        manaReserved: UInt8,
        modifierApplied: Bool
    ) {
        self.blueprintId = blueprintId
        self.cooldownRemaining = cooldownRemaining
        self.manaReserved = manaReserved
        self.modifierApplied = modifierApplied
    }
}

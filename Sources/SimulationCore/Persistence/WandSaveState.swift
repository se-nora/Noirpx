/// Wand loadout state for serialization (immutable blueprint + slot config).
public struct WandSaveState: Equatable, Sendable {
    public let capacity: UInt8
    public let activeSlotIndex: UInt8
    public let castDelayTicks: Int
    public let rechargeTimeTicks: Int
    public let manaMax: UInt8
    public let manaRegenPerTick: UInt8
    public let spreadDegrees: Int
    public let slots: [SpellSaveState?]  // count == capacity, index = slot index

    public init(
        capacity: UInt8,
        activeSlotIndex: UInt8,
        castDelayTicks: Int,
        rechargeTimeTicks: Int,
        manaMax: UInt8,
        manaRegenPerTick: UInt8,
        spreadDegrees: Int,
        slots: [SpellSaveState?]
    ) {
        self.capacity = capacity
        self.activeSlotIndex = activeSlotIndex
        self.castDelayTicks = castDelayTicks
        self.rechargeTimeTicks = rechargeTimeTicks
        self.manaMax = manaMax
        self.manaRegenPerTick = manaRegenPerTick
        self.spreadDegrees = spreadDegrees
        self.slots = slots
    }

    public init(fromWand wand: Wand) {
        self.capacity = UInt8(wand.capacity)
        self.activeSlotIndex = UInt8(wand.activeSlotIndex)
        self.castDelayTicks = wand.castDelayTicks
        self.rechargeTimeTicks = wand.rechargeTimeTicks
        self.manaMax = wand.manaMax
        self.manaRegenPerTick = wand.manaRegenPerTick
        self.spreadDegrees = wand.spreadDegrees
        self.slots = wand.slots.map { spell in
            guard let spell = spell else { return nil }
            return SpellSaveState(
                blueprintId: spell.blueprint.id,
                cooldownRemaining: spell.cooldownRemaining,
                manaReserved: spell.manaReserved,
                modifierApplied: spell.modifierApplied
            )
        }
    }
}

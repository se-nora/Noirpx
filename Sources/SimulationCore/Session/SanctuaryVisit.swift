/// What one sanctuary visit holds: the shop, when the run entered, and the
/// free perk choice.
public struct SanctuaryVisit: Equatable, Sendable {
    /// The level the run enters when it leaves: the run's level plus one.
    public let level: Int
    public internal(set) var shopInventory: SanctuaryShopInventory
    public let enteredAtTick: UInt64
    /// Free perks offered for this visit; the player takes at most one.
    public internal(set) var perkChoice: SanctuaryPerkChoice

    public init(level: Int, shopInventory: SanctuaryShopInventory, enteredAtTick: UInt64,
                perkChoice: SanctuaryPerkChoice) {
        self.level = level
        self.shopInventory = shopInventory
        self.enteredAtTick = enteredAtTick
        self.perkChoice = perkChoice
    }
}

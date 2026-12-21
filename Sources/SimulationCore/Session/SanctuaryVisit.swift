/// What one sanctuary visit holds: the shop, when the run entered, and the
/// free perk choice.
public struct SanctuaryVisit: Equatable, Sendable {
    /// Gold one shop reroll costs.
    public static let rerollPrice = 10
    /// The highest reroll index: the shop is rerolled once per visit.
    public static let maximumRerollIndex = 1

    /// The level the run enters when it leaves: the run's level plus one.
    public let level: Int
    public internal(set) var shopInventory: SanctuaryShopInventory
    public let enteredAtTick: UInt64
    /// Free perks offered for this visit; the player takes at most one.
    public internal(set) var perkChoice: SanctuaryPerkChoice
    /// Which shop draw the offers come from: 0 as generated on entry, 1 once
    /// rerolled. A new visit starts at 0.
    public internal(set) var rerollIndex: Int

    public init(level: Int, shopInventory: SanctuaryShopInventory, enteredAtTick: UInt64,
                perkChoice: SanctuaryPerkChoice, rerollIndex: Int = 0) {
        self.level = level
        self.shopInventory = shopInventory
        self.enteredAtTick = enteredAtTick
        self.perkChoice = perkChoice
        self.rerollIndex = rerollIndex
    }

    /// Whether this visit's reroll is spent.
    public var isRerollUsed: Bool { rerollIndex > 0 }
}

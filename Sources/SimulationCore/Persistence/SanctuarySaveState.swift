/// A run saved inside the sanctuary between two levels: the open shop, the free
/// perk choice and when the run entered. The sanctuary world is rebuilt from the
/// run seed.
public struct SanctuarySaveState: Equatable, Sendable {
    /// The most offers a shop holds (`SanctuaryShopInventory.maximumOffers`).
    public static let maximumOffers = SanctuaryShopInventory.maximumOffers
    /// The most perks a visit offers (`PerkGenerator`'s offer count).
    public static let maximumPerkOffers = PerkGenerator.offerCount

    /// The level the run enters when it leaves: the saved run's level plus one.
    public let level: Int
    public let enteredAtTick: UInt64
    /// The shop's generation seed: the run seed.
    public let generationSeed: UInt64
    /// The offers still for sale, in shop order.
    public let offers: [SanctuaryOfferSaveState]
    /// The visit's free perks and the one taken.
    public let perkChoice: SanctuaryPerkChoice
    /// The visit's reroll index: 0 unused, 1 rerolled once
    /// (`SanctuaryVisit.maximumRerollIndex`). A used index means the offers are
    /// the rerolled ones.
    public let rerollIndex: Int

    public init(
        level: Int,
        enteredAtTick: UInt64,
        generationSeed: UInt64,
        offers: [SanctuaryOfferSaveState],
        perkChoice: SanctuaryPerkChoice,
        rerollIndex: Int = 0
    ) {
        self.level = level
        self.enteredAtTick = enteredAtTick
        self.generationSeed = generationSeed
        self.offers = offers
        self.perkChoice = perkChoice
        self.rerollIndex = rerollIndex
    }
}

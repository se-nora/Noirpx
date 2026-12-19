/// A run saved inside the sanctuary between two levels: the open shop, the free
/// perk choice and when the run entered. The sanctuary world is rebuilt from the
/// run seed.
public struct SanctuarySaveState: Equatable, Sendable {
    /// The most spell offers a shop holds (`SanctuaryShopGenerator`'s largest stock).
    public static let maximumSpellOffers = SanctuaryShopGenerator.spellOfferCountRange.upperBound
    /// The most perks a visit offers (`PerkGenerator`'s offer count).
    public static let maximumPerkOffers = PerkGenerator.offerCount

    /// The level the run enters when it leaves: the saved run's level plus one.
    public let level: Int
    public let enteredAtTick: UInt64
    /// The shop's generation seed: the run seed.
    public let generationSeed: UInt64
    public let spellOffers: [SanctuarySpellOfferSaveState]
    /// `nil` once the wand offer was bought.
    public let wandOffer: SanctuaryWandOfferSaveState?
    /// The visit's free perks and the one taken.
    public let perkChoice: SanctuaryPerkChoice

    public init(
        level: Int,
        enteredAtTick: UInt64,
        generationSeed: UInt64,
        spellOffers: [SanctuarySpellOfferSaveState],
        wandOffer: SanctuaryWandOfferSaveState?,
        perkChoice: SanctuaryPerkChoice
    ) {
        self.level = level
        self.enteredAtTick = enteredAtTick
        self.generationSeed = generationSeed
        self.spellOffers = spellOffers
        self.wandOffer = wandOffer
        self.perkChoice = perkChoice
    }
}

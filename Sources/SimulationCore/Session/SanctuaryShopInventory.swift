/// Deterministic shop inventory for a sanctuary visit.
///
/// One ordered offer list, grouped by kind (spells, wands, flask fills, perks),
/// generated from the run seed, the level and the unlocked spell pool. No
/// restocking; purchases remove offers and keep the order of the rest.
public struct SanctuaryShopInventory: Equatable, Sendable {
    /// The offers in shop order: sorted by kind, deterministic per seed and level.
    public var offers: [SanctuaryShopOffer]
    /// The seed used for generation (for debugging/replay verification).
    public let generationSeed: UInt64

    /// Most offers one visit can hold: the generator's count for every kind.
    public static let maximumOffers = SanctuaryShopItem.Kind.allCases
        .map(SanctuaryShopGenerator.maximumCount(of:))
        .reduce(0, +)

    public init(offers: [SanctuaryShopOffer], generationSeed: UInt64) {
        self.offers = offers
        self.generationSeed = generationSeed
    }
}

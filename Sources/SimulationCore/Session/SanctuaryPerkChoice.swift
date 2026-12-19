/// The free perks one sanctuary visit offers and the one the player took.
///
/// Generated once on entry from the run seed, the run level and the perks the
/// run already holds; stored in the visit and the save, never recomputed
/// (only a legacy save without the block regenerates it on load).
public struct SanctuaryPerkChoice: Equatable, Sendable {
    /// The offered perks: 0...3, distinct, in `PerkGenerator` order.
    public let offers: [PerkType]
    /// The perk the player took; `nil` while the choice is open.
    public internal(set) var taken: PerkType?

    public init(offers: [PerkType], taken: PerkType?) {
        self.offers = offers
        self.taken = taken
    }

    /// No offers: the choice of a visit when every offerable perk is already held.
    public static let empty = SanctuaryPerkChoice(offers: [], taken: nil)

    /// Whether the player can still take one of the offered perks.
    public var isOpen: Bool { taken == nil && !offers.isEmpty }

    /// The choice a visit offers. `level` is the run level at sanctuary entry,
    /// the value the shop generator gets (not the visit's `level`, which is one
    /// higher); `activePerks` are the perks the run holds then, which are never
    /// offered again.
    public static func generate(seed: UInt64, level: Int, activePerks: Set<PerkType>) -> SanctuaryPerkChoice {
        let pool = PerkType.allCases.filter { !activePerks.contains($0) }
        let offers = PerkGenerator.generate(seed: seed, level: level, unlockedPerkPool: pool).map(\.type)
        return SanctuaryPerkChoice(offers: offers, taken: nil)
    }
}

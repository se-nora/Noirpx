/// A single offer in the sanctuary shop: what it sells and its gold price.
public struct SanctuaryShopOffer: Equatable, Sendable {
    /// Stable id within one visit: "spell:<blueprintId>", "wand:<ordinal>",
    /// "flask:<ordinal>" or "perk:<PerkType.description>". Ordinals count from
    /// 0 within a kind and survive purchases.
    public let id: String
    /// What the offer sells.
    public let item: SanctuaryShopItem
    /// Gold cost to purchase this offer.
    public let price: Int

    public init(id: String, item: SanctuaryShopItem, price: Int) {
        self.id = id
        self.item = item
        self.price = price
    }

    /// The kind of item this offer sells.
    public var kind: SanctuaryShopItem.Kind { item.kind }

    /// Id of the spell offer for `blueprintId`.
    public static func spellId(blueprintId: String) -> String { "spell:\(blueprintId)" }
    /// Id of the wand offer at `ordinal` among the visit's wands.
    public static func wandId(ordinal: Int) -> String { "wand:\(ordinal)" }
    /// Id of the flask-fill offer at `ordinal` among the visit's flask fills.
    public static func flaskFillId(ordinal: Int) -> String { "flask:\(ordinal)" }
    /// Id of the perk offer for `perk`.
    public static func perkId(_ perk: PerkType) -> String { "perk:\(perk.description)" }
}

/// One offer of a saved sanctuary shop: its price and what it sells. The offer
/// id is not stored; `offerId` derives it from the payload the way
/// `SanctuaryShopGenerator` builds it.
public struct SanctuaryOfferSaveState: Equatable, Sendable {
    /// What a saved offer sells.
    public enum Payload: Equatable, Sendable {
        case spell(blueprintId: String)
        /// `ordinal` is the wand's 0-based position among the visit's wands.
        case wand(ordinal: Int, wand: WandSaveState)
        /// `ordinal` is the fill's 0-based position among the visit's flask fills.
        case flaskFill(ordinal: Int, fill: FlaskFill)
        case perk(PerkType)
    }

    public let price: Int
    public let payload: Payload

    public init(price: Int, payload: Payload) {
        self.price = price
        self.payload = payload
    }

    /// The offer kind, which is also its save-format kind byte.
    public var kind: SanctuaryShopItem.Kind {
        switch payload {
        case .spell: return .spell
        case .wand: return .wand
        case .flaskFill: return .flaskFill
        case .perk: return .perk
        }
    }

    /// The offer's id in the restored shop.
    public var offerId: String {
        switch payload {
        case .spell(let blueprintId): return SanctuaryShopOffer.spellId(blueprintId: blueprintId)
        case .wand(let ordinal, _): return SanctuaryShopOffer.wandId(ordinal: ordinal)
        case .flaskFill(let ordinal, _): return SanctuaryShopOffer.flaskFillId(ordinal: ordinal)
        case .perk(let perk): return SanctuaryShopOffer.perkId(perk)
        }
    }
}

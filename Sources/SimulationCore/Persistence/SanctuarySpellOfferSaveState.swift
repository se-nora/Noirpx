/// One spell offer of a saved sanctuary shop. The offer id is not stored: it is
/// `"spell:" + blueprintId`, as `SanctuaryShopGenerator` builds it.
public struct SanctuarySpellOfferSaveState: Equatable, Sendable {
    public let blueprintId: String
    public let price: Int

    public init(blueprintId: String, price: Int) {
        self.blueprintId = blueprintId
        self.price = price
    }
}

/// The wand offer of a saved sanctuary shop. The offer id is not stored: it is
/// `"wand:\(index)"`, as `SanctuaryShopGenerator` builds it.
public struct SanctuaryWandOfferSaveState: Equatable, Sendable {
    public let index: Int
    public let price: Int
    public let wand: WandSaveState

    public init(index: Int, price: Int, wand: WandSaveState) {
        self.index = index
        self.price = price
        self.wand = wand
    }
}

/// Special-behavior bits a wand part can carry. `WandComposer.composeWand` gives
/// the wand the union of its parts' bits without changing any stat, and
/// `WandController` reads them while casting.
public struct WandPartFlags: OptionSet, Equatable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    /// Each fired spell also casts an unslotted firebolt at no cost.
    public static let alwaysCast = WandPartFlags(rawValue: 1 << 0)
    /// Casts cost no mana.
    public static let manaFree = WandPartFlags(rawValue: 1 << 1)
    /// Projectiles ignore wand spread.
    public static let noSpread = WandPartFlags(rawValue: 1 << 2)
    /// An ordinary step also fires the next spell, with no cast delay between them.
    public static let chainCast = WandPartFlags(rawValue: 1 << 3)

    /// Every bit defined above.
    public static let allKnown: WandPartFlags = [.alwaysCast, .manaFree, .noSpread, .chainCast]
}

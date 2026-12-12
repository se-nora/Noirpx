/// Special-behavior bits a wand part can carry. Stored and round-tripped only;
/// no system reads them yet, so they never affect `WandComposer.composeWand`.
public struct WandPartFlags: OptionSet, Equatable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    /// Reserved: a spell cast without being slotted.
    public static let alwaysCast = WandPartFlags(rawValue: 1 << 0)
    /// Reserved: casts cost no mana.
    public static let manaFree = WandPartFlags(rawValue: 1 << 1)
    /// Reserved: projectiles ignore wand spread.
    public static let noSpread = WandPartFlags(rawValue: 1 << 2)
    /// Reserved: a cast triggers the next slot immediately.
    public static let chainCast = WandPartFlags(rawValue: 1 << 3)

    /// Every bit defined above.
    public static let allKnown: WandPartFlags = [.alwaysCast, .manaFree, .noSpread, .chainCast]
}

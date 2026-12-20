/// What a sanctuary shop offer sells. Each case carries exactly the payload a
/// purchase applies, so an offer cannot be half a spell and half a wand.
public enum SanctuaryShopItem: Equatable, Sendable {
    /// A spell for the active wand's next free slot.
    case spell(Spell)
    /// A wand that replaces the active wand.
    case wand(Wand)
    /// A flask fill that replaces the flask's contents.
    case flaskFill(FlaskFill)
    /// A perk activated on purchase.
    case perk(PerkType)

    /// The offer kinds in shop order. The raw value is the save-format kind byte.
    public enum Kind: UInt8, CaseIterable, Comparable, Sendable {
        case spell = 0
        case wand = 1
        case flaskFill = 2
        case perk = 3

        public static func < (lhs: Kind, rhs: Kind) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    /// The kind of this item.
    public var kind: Kind {
        switch self {
        case .spell: return .spell
        case .wand: return .wand
        case .flaskFill: return .flaskFill
        case .perk: return .perk
        }
    }
}

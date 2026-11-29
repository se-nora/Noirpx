/// Damage types that flow through the resistance → armor → health pipeline.
///
/// Raw values are stable wire/digest values; `allCases` order is the canonical
/// iteration order and must not change.
public enum DamageType: UInt8, CaseIterable, Sendable {
    case physical = 0
    case fire = 1
    case acid = 2
    case electric = 3
    case frost = 4
    case explosive = 5
    case poison = 6
}

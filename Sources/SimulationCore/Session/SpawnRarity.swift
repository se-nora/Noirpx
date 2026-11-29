/// Rarity tier for spawn weighting.
internal enum SpawnRarity: Int, Equatable, Sendable, CaseIterable {
    case common = 100
    case uncommon = 50
    case rare = 15
    case legendary = 3
    var multiplier: Double { Double(rawValue) / 100.0 }
}
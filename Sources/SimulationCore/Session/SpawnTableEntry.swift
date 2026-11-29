/// One row in a biome's spawn table.
internal struct SpawnTableEntry: Equatable, Sendable {
    let kind: Creature.Kind
    let weight: Double
    let minPackSize: Int
    let maxPackSize: Int
    let rarity: SpawnRarity
    let sizeTier: SizeTier
    let spawnTags: [String]
    let spawnRules: [String]
    let depthScaling: Double
}
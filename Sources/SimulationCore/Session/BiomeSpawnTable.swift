/// Per-biome spawn configuration built from roster + species catalog.
internal struct BiomeSpawnTable: Sendable {
    let biomeName: String
    let entriesByBand: [Int: [SpawnTableEntry]]
    let packDefs: [Creature.Kind: PackDefinition]
    let baseBudget: Int
    let budgetDepthScaling: Double
}
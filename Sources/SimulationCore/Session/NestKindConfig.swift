/// How one biome configures one kind of nest.
struct NestKindConfig: Equatable, Sendable {
    let nestKind: SpawnerNest.NestKind
    /// Relative chance against the biome's other kinds. Above 0.
    let weight: Int
    /// Creatures the nest offers, when the biome's roster has them.
    let creatureKinds: [Creature.Kind]
    let spawnIntervalTicks: ClosedRange<Int>
    let maxAliveCreatures: ClosedRange<Int>
}

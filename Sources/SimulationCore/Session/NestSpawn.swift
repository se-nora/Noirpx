/// One spawner nest chosen by `generateNestSpawns`, not yet part of a run.
struct NestSpawn: Equatable, Sendable {
    /// The footprint's minimum-x, minimum-y cell in world coordinates (y up).
    let position: CellPosition
    let nestKind: SpawnerNest.NestKind
    /// Indices into the roster given to the generator, ascending.
    let rosterIndices: [Int]
    let spawnIntervalTicks: Int
    let maxAliveCreatures: Int
    let rngSeed: UInt64
}

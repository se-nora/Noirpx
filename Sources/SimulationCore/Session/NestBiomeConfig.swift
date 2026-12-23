/// The nest kinds of each level's biome, in `CaveBiomeRoster` order. The order
/// of the rows is part of what a seed generates.
enum NestBiomeConfig {
    static let levels: [[NestKindConfig]] = [
        [
            NestKindConfig(nestKind: .organic, weight: 1, creatureKinds: [.crawler, .scuttler, .bounder],
                           spawnIntervalTicks: 600...900, maxAliveCreatures: 2...3),
        ],
        [
            NestKindConfig(nestKind: .mechanical, weight: 3, creatureKinds: [.basher, .skitter],
                           spawnIntervalTicks: 600...900, maxAliveCreatures: 2...3),
            NestKindConfig(nestKind: .organic, weight: 2, creatureKinds: [.skitter],
                           spawnIntervalTicks: 480...780, maxAliveCreatures: 2...3),
        ],
        [
            NestKindConfig(nestKind: .mechanical, weight: 3, creatureKinds: [.basher, .spitling],
                           spawnIntervalTicks: 540...840, maxAliveCreatures: 2...3),
            NestKindConfig(nestKind: .organic, weight: 2, creatureKinds: [.bounder, .spitling],
                           spawnIntervalTicks: 480...780, maxAliveCreatures: 2...3),
        ],
        [
            NestKindConfig(nestKind: .organic, weight: 1, creatureKinds: [.crawler, .scuttler, .spitling, .burstback],
                           spawnIntervalTicks: 480...780, maxAliveCreatures: 2...4),
        ],
        [
            NestKindConfig(nestKind: .crystal, weight: 3, creatureKinds: [.crawler, .spitling, .turretmoth],
                           spawnIntervalTicks: 480...780, maxAliveCreatures: 2...4),
            NestKindConfig(nestKind: .organic, weight: 2, creatureKinds: [.basher, .burstback],
                           spawnIntervalTicks: 480...780, maxAliveCreatures: 2...3),
        ],
        [
            NestKindConfig(nestKind: .organic, weight: 4, creatureKinds: [.scuttler, .spitling, .burstback],
                           spawnIntervalTicks: 360...660, maxAliveCreatures: 3...4),
            NestKindConfig(nestKind: .crystal, weight: 1, creatureKinds: [.turretmoth],
                           spawnIntervalTicks: 480...780, maxAliveCreatures: 2...3),
        ],
        [
            NestKindConfig(nestKind: .mechanical, weight: 3, creatureKinds: [.basher, .turretmoth],
                           spawnIntervalTicks: 360...660, maxAliveCreatures: 2...4),
            NestKindConfig(nestKind: .organic, weight: 2, creatureKinds: [.spitling, .burstback],
                           spawnIntervalTicks: 360...660, maxAliveCreatures: 3...4),
        ],
        [
            NestKindConfig(nestKind: .crystal, weight: 3, creatureKinds: [.spitling, .turretmoth],
                           spawnIntervalTicks: 300...600, maxAliveCreatures: 3...4),
            NestKindConfig(nestKind: .mechanical, weight: 2, creatureKinds: [.burstback, .turretmoth],
                           spawnIntervalTicks: 300...600, maxAliveCreatures: 2...4),
            NestKindConfig(nestKind: .organic, weight: 1, creatureKinds: [.bounder],
                           spawnIntervalTicks: 300...600, maxAliveCreatures: 3...4),
        ],
    ]

    /// The kinds of a 1-indexed level; levels outside the table take its ends.
    static func kinds(forLevel level: Int) -> [NestKindConfig] {
        levels[max(1, min(level, levels.count)) - 1]
    }
}

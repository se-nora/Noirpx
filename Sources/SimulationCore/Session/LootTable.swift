/// A species' weighted loot rolls. Rolled once per death with a local
/// `SplitMix64` seeded from the run seed, creature id, and death tick, so loot
/// never draws from `Simulation.randomState` and replays exactly.
public struct LootTable: Equatable, Sendable {
    /// Number of weighted picks per death.
    public let rolls: Int
    /// Weighted outcomes, picked by cumulative weight in array order.
    public let entries: [LootEntry]

    public init(rolls: Int, entries: [LootEntry]) {
        self.rolls = rolls
        self.entries = entries
    }

    /// No rolls: worms and splitter species (splits cannot farm loot).
    public static let none = LootTable(rolls: 0, entries: [])

    /// The default table for ground and air species: mostly nothing, some gold,
    /// rarely a water flask.
    public static let standard = LootTable(rolls: 1, entries: [
        LootEntry(drop: nil, weight: 6),
        LootEntry(drop: .gold(amount: 3), weight: 3),
        LootEntry(drop: .flask(FlaskFill(material: .water, cells: 6)), weight: 1),
    ])

    /// Most drops one death can produce, carried flask, guaranteed gold and wand parts included.
    public static let maxDropsPerDeath = 4

    /// Per-death loot seed. Each step is finalized through `SplitMix64` so
    /// neighbouring creature ids and ticks give unrelated streams.
    public static func seed(runSeed: UInt64, creatureId: UInt64, deathTick: UInt64) -> UInt64 {
        var mixer = SplitMix64(seed: runSeed ^ 0x4c4f4f545f534545)
        var value = mixer.next()
        mixer = SplitMix64(seed: value ^ creatureId)
        value = mixer.next()
        mixer = SplitMix64(seed: value ^ deathTick)
        return mixer.next()
    }

    /// Drops for one death, in order: the carried flask if any, the species'
    /// guaranteed gold if any, then `rolls` weighted picks. Picks stop at
    /// `maxDropsPerDeath`; once a flask is in the list, flask entries leave the
    /// candidates, so a death yields at most one flask.
    public static func drops(for species: CreatureSpecies, carriedFlask: FlaskFill?, seed: UInt64) -> [LootDrop] {
        var drops: [LootDrop] = []
        if let carriedFlask {
            drops.append(.flask(carriedFlask))
        }
        if species.goldDropCount > 0 {
            drops.append(.gold(amount: species.goldDropCount))
        }
        let table = species.lootTable
        var random = SplitMix64(seed: seed)
        for _ in 0..<max(0, table.rolls) {
            guard drops.count < maxDropsPerDeath else { break }
            let hasFlask = drops.contains { isFlask($0) }
            let candidates = hasFlask ? table.entries.filter { !isFlask($0.drop) } : table.entries
            let totalWeight = candidates.reduce(0) { $0 + max(0, $1.weight) }
            guard totalWeight > 0 else { break }
            let roll = Int(random.next() % UInt64(totalWeight))
            var cumulative = 0
            for entry in candidates {
                cumulative += max(0, entry.weight)
                if roll < cumulative {
                    if let drop = entry.drop {
                        drops.append(drop)
                    }
                    break
                }
            }
        }
        return drops
    }

    /// `drops` followed by the death's wand parts, which take only the room gold
    /// and flask drops leave under `maxDropsPerDeath`.
    public static func deathDrops(for species: CreatureSpecies, partLoot: WandPartLoot,
                                  carriedFlask: FlaskFill?, seed: UInt64,
                                  level: Int, creatureId: UInt64) -> [LootDrop] {
        let base = drops(for: species, carriedFlask: carriedFlask, seed: seed)
        let parts = partLoot.parts(seed: seed, level: level, creatureId: creatureId,
                                   limit: maxDropsPerDeath - base.count)
        return base + parts.map(LootDrop.wandPart)
    }

    private static func isFlask(_ drop: LootDrop?) -> Bool {
        if case .flask = drop { return true }
        return false
    }
}

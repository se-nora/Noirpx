/// A species' wand-part drops. Rolled once per death from a salted `SplitMix64`
/// stream of the per-death loot seed, so parts never draw from
/// `Simulation.randomState` and never shift the `LootTable` rolls.
public enum WandPartLoot: Equatable, Sendable {
    /// No parts.
    case none
    /// Each entry is rolled independently, in array order.
    case chances([WandPartDropEntry])
    /// Template parts (their `partId` is unused); one to three drop, none twice.
    case carriedLoadout([WandPart])

    /// Most parts one death can produce.
    public static let maxPartsPerDeath = 3

    /// Separates the part stream from the loot stream of the same seed ("WANDPART").
    public static let streamSalt: UInt64 = 0x57414E4450415254

    /// The id of the `index`-th part of a death, unique within a run.
    public static func partId(level: Int, creatureId: UInt64, index: Int) -> String {
        "part-L\(level)-C\(creatureId)-\(index)"
    }

    /// The parts of one death: at most `min(maxPartsPerDeath, limit)`, with empty
    /// flags for chance rolls. A smaller `limit` cuts the tail of the same roll.
    public func parts(seed: UInt64, level: Int, creatureId: UInt64, limit: Int) -> [WandPart] {
        let cap = min(Self.maxPartsPerDeath, max(0, limit))
        guard cap > 0 else { return [] }
        var random = SplitMix64(seed: seed ^ Self.streamSalt)
        var parts: [WandPart] = []
        switch self {
        case .none:
            break
        case .chances(let entries):
            for entry in entries {
                guard parts.count < cap else { break }
                let chance = entry.dropChance.isFinite ? min(max(entry.dropChance, 0), 1) : 0
                let threshold = UInt64((chance * 1_000_000).rounded())
                guard random.next() % 1_000_000 < threshold else { continue }
                let tiers = entry.tierWeights.keys.sorted()
                let totalWeight = tiers.reduce(0) { $0 + max(0, entry.tierWeights[$1, default: 0]) }
                guard totalWeight > 0 else { continue }
                let roll = Int(random.next() % UInt64(totalWeight))
                var cumulative = 0
                for tier in tiers {
                    cumulative += max(0, entry.tierWeights[tier, default: 0])
                    if roll < cumulative {
                        let id = Self.partId(level: level, creatureId: creatureId, index: parts.count)
                        parts.append(WandPart(partType: entry.partType, tier: tier, partId: id))
                        break
                    }
                }
            }
        case .carriedLoadout(let templates):
            let drawn = 1 + Int(random.next() % UInt64(Self.maxPartsPerDeath))
            var indices = Array(templates.indices)
            for index in 0..<min(drawn, templates.count, cap) {
                let pick = index + Int(random.next() % UInt64(indices.count - index))
                indices.swapAt(index, pick)
                let template = templates[indices[index]]
                parts.append(WandPart(partType: template.partType,
                                      tier: template.tier,
                                      statDeltas: template.statDeltas,
                                      flags: template.flags,
                                      partId: Self.partId(level: level, creatureId: creatureId, index: index)))
            }
        }
        return parts
    }
}

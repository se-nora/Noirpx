/// Which wand parts each creature kind drops. The switch is exhaustive, so a new
/// kind has to decide.
public enum WandPartDropTable {
    public static func loot(for kind: Creature.Kind) -> WandPartLoot {
        switch kind {
        case .crawler:
            return chances(dropChance: 0.10)
        case .basher:
            return chances(dropChance: 0.20)
        case .spitling:
            return loadout(coreTier: 0, gripTier: 0, emitterTier: 0)
        case .burstback:
            return loadout(coreTier: 0, gripTier: 1, emitterTier: 0)
        case .turretmoth:
            return loadout(coreTier: 1, gripTier: 0, emitterTier: 1)
        case .scuttler, .bounder, .skitter, .emberwing, .slimeskimmer, .crystalstalker,
             .chargeshade, .healmender, .cowardmite, .suicidegrub, .smallWorm, .largeWorm,
             .broodmaw, .broodmite, .splitwing, .splitling, .hexmage,
             .summoner, .minion:
            return .none
        }
    }

    /// Core, grip, and emitter, each at `dropChance` with the standard tiers.
    private static func chances(dropChance: Double) -> WandPartLoot {
        .chances([WandPartType.core, .grip, .emitter].map {
            WandPartDropEntry(partType: $0,
                              tierWeights: WandPartDropEntry.standardTierWeights,
                              dropChance: dropChance)
        })
    }

    /// The parts a wand-carrying kind is considered to hold.
    private static func loadout(coreTier: UInt8, gripTier: UInt8, emitterTier: UInt8) -> WandPartLoot {
        .carriedLoadout([
            WandPart(partType: .core, tier: coreTier, partId: ""),
            WandPart(partType: .grip, tier: gripTier, partId: ""),
            WandPart(partType: .emitter, tier: emitterTier, partId: ""),
        ])
    }
}

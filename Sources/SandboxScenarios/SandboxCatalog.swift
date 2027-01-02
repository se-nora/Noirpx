/// Every showcase scenario, in listing and render order. Adding a scenario is
/// one file in `Scenarios/` declaring `extension SandboxScenario { static let ... }`
/// plus one line here.
public enum SandboxCatalog {
    public static let all: [SandboxScenario] = [
        .lavaMeetsWater,
        .fireboltOilPool,
        .creaturesLavaTrench,
        .lavaThroughFire,
        .explosionFlash,
        .explosionBlastShape,
        .brakedFall,
        .creaturePaletteLineup,
        .levelTransitionShowcase,
        .corpseBurnLoot,
        .wandPartSalvage,
        .timerPayloadBomb,
        .lightThroughLiquids,
        .explosionBrushCraters,
        .turretmothBoltHitsPlayer,
        .hazardDamageTicks,
        .paintedBlastCreatureReach,
        .playerHazardStatuses,
        .levelExitBand,
        .guideCorridorDescent,
        .streamedLavaBand,
        .streamedBandBoundary,
        .waterGlint,
        .perkGlassCannonMeleeImmunity,
        .streamedFallDeath,
        .streamedCreatureEncounter,
        .streamedGoldPickup,
        .streamedFallThenHazard,
        .emissiveSelfLight,
        .streamedSanctuaryCrossing,
        .streamedTerritoryAggro,
        .streamedTerritoryPatrol,
        .bombCrater,
        .creatureUnderpassChase,
        .explosionPropagation,
        .playerStatusEffects,
        .jumpBufferLanding,
        .liquidCurrentCarry,
        .drawManyVolley,
        .wandPartFlags,
        .nestedPayloadChain,
        .payloadSpeedUp,
        .creatureFactionBrawl,
        .hexmageVolley,
        .streamedLitBackground,
        .streamedBiomeTransition,
        .streamedRangedCreatureShot,
        .liquidImpactSplash,
        .audioEngineFoundation,
        .bossFacetRegent,
        .creatureSpeciesGallery,
        .summonerCallsMinions,
        .playerBodySplash,
        .witchWalkStepJump,
        .witchHatBlownOff,
        .witchLooseParts,
        .materialTerrainTiers,
        .witchDeathCollapse,
        .wandLightDarkCave,
        .generatedShaftDescent,
        .generatedWaterBasinWade,
        .thermalLavaCrust,
        .thermalIceOnLava,
        .thermalIceInWater,
        .thermalFireAndWater,
        .thermalFrozenVault,
        .thermalEmberShafts,
        .streamedStartFloor,
    ]

    /// The scenarios the app's sandbox screen plays, in catalog order: its
    /// worker plays only Cave Runs.
    public static let appPlayable: [SandboxScenario] = all.filter { $0.runKind == .cave }

    /// The catalog scenario with `id`, or nil.
    public static func scenario(id: String) -> SandboxScenario? {
        all.first { $0.id == id }
    }

    /// Validates each scenario in order and rejects a repeated id.
    public static func validate(_ scenarios: [SandboxScenario] = all) throws {
        var seen: Set<String> = []
        for scenario in scenarios {
            try scenario.validate()
            guard seen.insert(scenario.id).inserted else { throw SandboxError.duplicateId(scenario.id) }
        }
    }
}

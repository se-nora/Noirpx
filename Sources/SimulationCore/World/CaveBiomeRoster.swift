/// CaveBiomeRoster — deterministic eight-biome roster for Cave Run.
/// Maps levels 1…8 to distinct biome configs with unique material palettes,
/// carve parameters, and hazard tables. Level > 8 clamps to biome 8.
///
/// Selection is a pure function of level + height; no RNG involved.
/// All configs use the existing `CaveBiomeConfig` / `CaveBiomeBand` / `CaveBiomeDensity` types.
import Foundation
import simd

public struct CaveBiomeRoster: Sendable {

    // MARK: - Spec type (private implementation detail)

    private struct BiomeSpec: Sendable {
        let name: String
        let bandProportions: (deep: Double, mid: Double, surface: Double) // sum ≈ 1.0
        let deepDensities: [Material: CaveBiomeDensity]
        let midDensities: [Material: CaveBiomeDensity]
        let surfaceDensities: [Material: CaveBiomeDensity]
        let deepCarve: (threshold: Double, frequency: Double, maxPools: Int, maxPockets: Int, maxVeins: Int)
        let midCarve: (threshold: Double, frequency: Double, maxPools: Int, maxPockets: Int, maxVeins: Int)
        let surfaceCarve: (threshold: Double, frequency: Double, maxPools: Int, maxPockets: Int, maxVeins: Int)
        /// Percentage of this biome's pools and puddles that hold each liquid.
        let basinLiquids: [Material: Double]
        let creatureRoster: [CreatureRosterEntry]
        let ambientColor: SIMD3<Float>
        let ambientLight: Float
        /// Temperature of the level's surroundings in °C.
        let ambientCelsius: Int
        let hazards: [BiomeHazard.Kind]
        let motifs: [String]
        let structureKind: CaveStructureKind
        let palette: [Material]
    }

    // MARK: - Eight biome specs

    // Level 1 — Mossy Surface (replaces "surface")
    private static let spec1 = BiomeSpec(
        name: "Mossy Surface",
        bandProportions: (1.0/3.0, 1.0/3.0, 1.0/3.0),
        deepDensities: [
            .slime:  CaveBiomeDensity(multiplier: 2.2, maxPlacements: nil, edgeMargin: 1),
            .blood:  CaveBiomeDensity(multiplier: 1.8, maxPlacements: nil, edgeMargin: 1),
            .water:  CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
            .pitch:  CaveBiomeDensity(multiplier: 1.2, maxPlacements: nil, edgeMargin: 1),
            .oil:    CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .gold:   CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .ice:    CaveBiomeDensity(multiplier: 0.1, maxPlacements: 0, edgeMargin: 2),
            .lava:   CaveBiomeDensity(multiplier: 0.2, maxPlacements: 1, edgeMargin: 2),
            .acid:   CaveBiomeDensity(multiplier: 0.1, maxPlacements: 0, edgeMargin: 2),
        ],
        midDensities: [
            .ice:      CaveBiomeDensity(multiplier: 2.0, maxPlacements: nil, edgeMargin: 1),
            .gold:     CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
            .slime:    CaveBiomeDensity(multiplier: 1.8, maxPlacements: nil, edgeMargin: 1),
            .blood:    CaveBiomeDensity(multiplier: 1.2, maxPlacements: nil, edgeMargin: 1),
            .pitch:    CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
            .oil:      CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
            .water:    CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .gunpowder: CaveBiomeDensity(multiplier: 0.3, maxPlacements: nil, edgeMargin: 1),
            .magicLiquid: CaveBiomeDensity(multiplier: 0.2, maxPlacements: 1, edgeMargin: 2),
        ],
        surfaceDensities: [
            .ice:        CaveBiomeDensity(multiplier: 2.5, maxPlacements: nil, edgeMargin: 1),
            .gold:       CaveBiomeDensity(multiplier: 2.0, maxPlacements: nil, edgeMargin: 1),
            .slime:      CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
            .water:      CaveBiomeDensity(multiplier: 1.2, maxPlacements: nil, edgeMargin: 1),
            .pitch:      CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
            .oil:        CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
            .blood:      CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
            .lava:       CaveBiomeDensity(multiplier: 0.1, maxPlacements: 0, edgeMargin: 2),
            .acid:       CaveBiomeDensity(multiplier: 0.05, maxPlacements: 0, edgeMargin: 2),
        ],
        deepCarve:    (0.36, 0.03, 4, 4, 4),
        midCarve:     (0.32, 0.025, 3, 5, 3),
        surfaceCarve: (0.35, 0.02, 2, 3, 2),
        basinLiquids: [.water: 30, .slime: 30, .blood: 18, .oil: 14, .lava: 3, .magicLiquid: 3, .acid: 2],
        creatureRoster: [
            CreatureRosterEntry(kind: .crawler, countBudget: 3, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .scuttler, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .bounder, countBudget: 1, depthScaling: 0.8, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .slimeskimmer, countBudget: 1, depthScaling: 1.0, spawnRules: ["validFloor", "inSlime"]),
            CreatureRosterEntry(kind: .cowardmite, countBudget: 1, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .healmender, countBudget: 1, depthScaling: 1.0, spawnRules: ["validFloor", "air"]),
        ],
        ambientColor: SIMD3<Float>(0.35, 0.45, 0.30),
        ambientLight: 0.65,
        ambientCelsius: 20,
        hazards: [],
        motifs: ["mossColumn", "rootCanopy", "glowingPool"],
        structureKind: .mossColumn,
        palette: [.slime, .gold, .pitch, .ice, .water]
    )

    // Level 2 — Collapsed Mine (preserves existing collapsedMine exactly)
    private static let spec2 = BiomeSpec(
        name: "Collapsed Mine",
        bandProportions: (1.0/3.0, 1.0/3.0, 1.0/3.0),
        deepDensities: [
            .lava:          CaveBiomeDensity(multiplier: 3.5, maxPlacements: nil, edgeMargin: 1),
            .acid:          CaveBiomeDensity(multiplier: 3.0, maxPlacements: nil, edgeMargin: 1),
            .gunpowder:     CaveBiomeDensity(multiplier: 2.5, maxPlacements: nil, edgeMargin: 1),
            .slime:         CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
            .gold:          CaveBiomeDensity(multiplier: 0.6, maxPlacements: nil, edgeMargin: 1),
            .ice:           CaveBiomeDensity(multiplier: 0.05, maxPlacements: 0, edgeMargin: 2),
            .magicLiquid:   CaveBiomeDensity(multiplier: 0.4, maxPlacements: nil, edgeMargin: 1),
            .pitch:         CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
            .oil:           CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
        ],
        midDensities: [
            .pitch:        CaveBiomeDensity(multiplier: 3.0, maxPlacements: nil, edgeMargin: 1),
            .oil:          CaveBiomeDensity(multiplier: 2.5, maxPlacements: nil, edgeMargin: 1),
            .slime:        CaveBiomeDensity(multiplier: 2.0, maxPlacements: nil, edgeMargin: 1),
            .blood:        CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
            .acid:         CaveBiomeDensity(multiplier: 0.6, maxPlacements: nil, edgeMargin: 1),
            .lava:         CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
            .gold:         CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .gunpowder:    CaveBiomeDensity(multiplier: 0.7, maxPlacements: nil, edgeMargin: 1),
            .magicLiquid:  CaveBiomeDensity(multiplier: 0.4, maxPlacements: nil, edgeMargin: 1),
        ],
        surfaceDensities: [
            .ice:           CaveBiomeDensity(multiplier: 2.5, maxPlacements: nil, edgeMargin: 1),
            .gold:          CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
            .slime:         CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .lava:          CaveBiomeDensity(multiplier: 0.4, maxPlacements: 2, edgeMargin: 2),
            .acid:          CaveBiomeDensity(multiplier: 0.3, maxPlacements: 1, edgeMargin: 2),
            .pitch:         CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
            .oil:           CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
            .blood:         CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
            .magicLiquid:   CaveBiomeDensity(multiplier: 0.2, maxPlacements: 1, edgeMargin: 2),
        ],
        deepCarve:    (0.30, 0.04, 6, 8, 6),
        midCarve:     (0.32, 0.03, 5, 6, 4),
        surfaceCarve: (0.32, 0.025, 3, 4, 2),
        basinLiquids: [.lava: 19, .oil: 16, .slime: 16, .acid: 16, .water: 15, .blood: 12, .magicLiquid: 6],
        creatureRoster: [
            CreatureRosterEntry(kind: .basher, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .crawler, countBudget: 2, depthScaling: 1.2, spawnRules: ["validFloor", "nearLava"]),
            CreatureRosterEntry(kind: .skitter, countBudget: 1, depthScaling: 0.5, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .emberwing, countBudget: 1, depthScaling: 0.8, spawnRules: ["validFloor", "nearLava", "air"]),
            CreatureRosterEntry(kind: .suicidegrub, countBudget: 1, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .healmender, countBudget: 1, depthScaling: 1.0, spawnRules: ["validFloor", "air"]),
            CreatureRosterEntry(kind: .cowardmite, countBudget: 1, depthScaling: 1.0, spawnRules: ["validFloor"]),
        ],
        ambientColor: SIMD3<Float>(0.55, 0.50, 0.40),
        ambientLight: 0.55,
        ambientCelsius: 20,
        hazards: [],
        motifs: ["timberSupport", "minecartTrack", "oreVein"],
        structureKind: .timberSupport,
        palette: [.pitch, .gold, .lava, .slime, .acid]
    )

    // Level 3 — Coal Works
    private static let spec3 = BiomeSpec(
        name: "Coal Works",
        bandProportions: (0.35, 0.35, 0.30),
        deepDensities: [
            .pitch:       CaveBiomeDensity(multiplier: 3.5, maxPlacements: nil, edgeMargin: 1),
            .oil:         CaveBiomeDensity(multiplier: 3.0, maxPlacements: nil, edgeMargin: 1),
            .gunpowder:   CaveBiomeDensity(multiplier: 2.8, maxPlacements: nil, edgeMargin: 1),
            .gold:        CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
            .slime:       CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .blood:       CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
            .magicLiquid: CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
            .lava:        CaveBiomeDensity(multiplier: 0.3, maxPlacements: 2, edgeMargin: 2),
            .acid:        CaveBiomeDensity(multiplier: 0.2, maxPlacements: 1, edgeMargin: 2),
        ],
        midDensities: [
            .pitch:       CaveBiomeDensity(multiplier: 2.5, maxPlacements: nil, edgeMargin: 1),
            .oil:         CaveBiomeDensity(multiplier: 2.2, maxPlacements: nil, edgeMargin: 1),
            .slime:       CaveBiomeDensity(multiplier: 1.8, maxPlacements: nil, edgeMargin: 1),
            .blood:       CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
            .gunpowder:   CaveBiomeDensity(multiplier: 1.2, maxPlacements: nil, edgeMargin: 1),
            .gold:        CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .magicLiquid: CaveBiomeDensity(multiplier: 0.4, maxPlacements: nil, edgeMargin: 1),
            .ice:         CaveBiomeDensity(multiplier: 0.2, maxPlacements: 0, edgeMargin: 2),
        ],
        surfaceDensities: [
            .ice:         CaveBiomeDensity(multiplier: 2.2, maxPlacements: nil, edgeMargin: 1),
            .gold:        CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
            .pitch:       CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .oil:         CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .slime:       CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
            .blood:       CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
            .gunpowder:   CaveBiomeDensity(multiplier: 0.4, maxPlacements: nil, edgeMargin: 1),
            .magicLiquid: CaveBiomeDensity(multiplier: 0.2, maxPlacements: 1, edgeMargin: 2),
        ],
        deepCarve:    (0.28, 0.05, 5, 6, 7),
        midCarve:     (0.32, 0.04, 4, 5, 5),
        surfaceCarve: (0.34, 0.025, 2, 3, 3),
        basinLiquids: [.oil: 36, .slime: 18, .water: 15, .blood: 15, .magicLiquid: 6, .lava: 6, .acid: 4],
        creatureRoster: [
            CreatureRosterEntry(kind: .basher, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .bounder, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .emberwing, countBudget: 1, depthScaling: 0.5, spawnRules: ["validFloor", "nearLava", "air"]),
            CreatureRosterEntry(kind: .spitling, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor", "air"]),
            CreatureRosterEntry(kind: .chargeshade, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .splitwing, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor", "air"]),
            CreatureRosterEntry(kind: .skitter, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor"]),
        ],
        ambientColor: SIMD3<Float>(0.20, 0.20, 0.20),
        ambientLight: 0.45,
        ambientCelsius: 20,
        hazards: [],
        motifs: ["coalSeam", "shaftElevator", "sootVent"],
        structureKind: .coalSeam,
        palette: [.pitch, .gold, .lava, .slime, .ash]
    )

    // Level 4 — Flooded Galleries
    private static let spec4 = BiomeSpec(
        name: "Flooded Galleries",
        bandProportions: (0.35, 0.35, 0.30),
        deepDensities: [
            .water:         CaveBiomeDensity(multiplier: 4.0, maxPlacements: nil, edgeMargin: 1),
            .acid:          CaveBiomeDensity(multiplier: 2.5, maxPlacements: nil, edgeMargin: 1),
            .slime:         CaveBiomeDensity(multiplier: 2.0, maxPlacements: nil, edgeMargin: 1),
            .magicLiquid:   CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
            .blood:         CaveBiomeDensity(multiplier: 1.2, maxPlacements: nil, edgeMargin: 1),
            .oil:           CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
            .pitch:         CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
            .ice:           CaveBiomeDensity(multiplier: 0.05, maxPlacements: 0, edgeMargin: 2),
            .lava:          CaveBiomeDensity(multiplier: 0.1, maxPlacements: 0, edgeMargin: 2),
        ],
        midDensities: [
            .water:         CaveBiomeDensity(multiplier: 3.0, maxPlacements: nil, edgeMargin: 1),
            .slime:         CaveBiomeDensity(multiplier: 2.2, maxPlacements: nil, edgeMargin: 1),
            .blood:         CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
            .oil:           CaveBiomeDensity(multiplier: 1.2, maxPlacements: nil, edgeMargin: 1),
            .magicLiquid:   CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .acid:          CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
            .pitch:         CaveBiomeDensity(multiplier: 0.6, maxPlacements: nil, edgeMargin: 1),
            .gold:          CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
        ],
        surfaceDensities: [
            .water:         CaveBiomeDensity(multiplier: 2.5, maxPlacements: nil, edgeMargin: 1),
            .ice:           CaveBiomeDensity(multiplier: 2.0, maxPlacements: nil, edgeMargin: 1),
            .slime:         CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
            .magicLiquid:   CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .gold:          CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
            .blood:         CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
            .pitch:         CaveBiomeDensity(multiplier: 0.4, maxPlacements: nil, edgeMargin: 1),
            .acid:          CaveBiomeDensity(multiplier: 0.3, maxPlacements: 1, edgeMargin: 2),
        ],
        deepCarve:    (0.34, 0.03, 6, 4, 3),
        midCarve:     (0.32, 0.025, 5, 5, 3),
        surfaceCarve: (0.34, 0.02, 4, 3, 2),
        basinLiquids: [.water: 35, .slime: 18, .acid: 12, .magicLiquid: 11, .blood: 11, .oil: 10, .lava: 3],
        creatureRoster: [
            CreatureRosterEntry(kind: .crawler, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .scuttler, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .slimeskimmer, countBudget: 2, depthScaling: 1.2, spawnRules: ["validFloor", "inSlime"]),
            CreatureRosterEntry(kind: .spitling, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor", "air"]),
            CreatureRosterEntry(kind: .burstback, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor", "air"]),
            CreatureRosterEntry(kind: .healmender, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor", "air"]),
            CreatureRosterEntry(kind: .crystalstalker, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor"]),
        ],
        ambientColor: SIMD3<Float>(0.25, 0.35, 0.55),
        ambientLight: 0.50,
        ambientCelsius: 12,
        hazards: [],
        motifs: ["stalactiteForest", "crystalPool", "submergedRuins"],
        structureKind: .submergedRuins,
        palette: [.water, .ice, .pitch, .slime, .gold]
    )

    // Level 5 — Frozen Vault
    private static let spec5 = BiomeSpec(
        name: "Frozen Vault",
        bandProportions: (0.35, 0.35, 0.30),
        deepDensities: [
            .ice:           CaveBiomeDensity(multiplier: 4.0, maxPlacements: nil, edgeMargin: 1),
            .slime:         CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
            .blood:         CaveBiomeDensity(multiplier: 1.2, maxPlacements: nil, edgeMargin: 1),
            .gold:          CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .magicLiquid:   CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
            .pitch:         CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
            .oil:           CaveBiomeDensity(multiplier: 0.3, maxPlacements: nil, edgeMargin: 1),
            .lava:          CaveBiomeDensity(multiplier: 0.01, maxPlacements: 0, edgeMargin: 2),
            .acid:          CaveBiomeDensity(multiplier: 0.01, maxPlacements: 0, edgeMargin: 2),
        ],
        midDensities: [
            .ice:           CaveBiomeDensity(multiplier: 3.0, maxPlacements: nil, edgeMargin: 1),
            .gold:          CaveBiomeDensity(multiplier: 2.0, maxPlacements: nil, edgeMargin: 1),
            .slime:         CaveBiomeDensity(multiplier: 1.8, maxPlacements: nil, edgeMargin: 1),
            .water:         CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .magicLiquid:   CaveBiomeDensity(multiplier: 0.6, maxPlacements: nil, edgeMargin: 1),
            .blood:         CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
            .pitch:         CaveBiomeDensity(multiplier: 0.4, maxPlacements: nil, edgeMargin: 1),
        ],
        surfaceDensities: [
            .ice:           CaveBiomeDensity(multiplier: 3.0, maxPlacements: nil, edgeMargin: 1),
            .gold:          CaveBiomeDensity(multiplier: 2.5, maxPlacements: nil, edgeMargin: 1),
            .water:         CaveBiomeDensity(multiplier: 1.2, maxPlacements: nil, edgeMargin: 1),
            .slime:         CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .magicLiquid:   CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
            .pitch:         CaveBiomeDensity(multiplier: 0.4, maxPlacements: nil, edgeMargin: 1),
            .oil:           CaveBiomeDensity(multiplier: 0.3, maxPlacements: nil, edgeMargin: 1),
        ],
        deepCarve:    (0.32, 0.08, 2, 3, 2),
        midCarve:     (0.30, 0.07, 2, 3, 2),
        surfaceCarve: (0.34, 0.04, 2, 2, 1),
        basinLiquids: [.water: 28, .slime: 26, .blood: 18, .magicLiquid: 14, .oil: 10, .lava: 2, .acid: 2],
        creatureRoster: [
            CreatureRosterEntry(kind: .basher, countBudget: 1, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .crawler, countBudget: 2, depthScaling: 1.2, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .crystalstalker, countBudget: 1, depthScaling: 0.8, spawnRules: ["validFloor", "onCeiling", "inIce"]),
            CreatureRosterEntry(kind: .spitling, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor", "air"]),
            CreatureRosterEntry(kind: .burstback, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor", "air"]),
            CreatureRosterEntry(kind: .turretmoth, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .suicidegrub, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .healmender, countBudget: 1, depthScaling: 1.0, spawnRules: ["validFloor", "air"]),
        ],
        ambientColor: SIMD3<Float>(0.30, 0.50, 0.75),
        ambientLight: 0.35,
        ambientCelsius: -5,
        hazards: [.fallingIce],
        motifs: ["iceSpear", "frostCrystal", "glacialCrevasse"],
        structureKind: .frostCrystal,
        palette: [.ice, .pitch, .gold, .slime, .crystal]
    )

    // Level 6 — Fungal Hollow
    private static let spec6 = BiomeSpec(
        name: "Fungal Hollow",
        bandProportions: (0.35, 0.35, 0.30),
        deepDensities: [
            .slime:         CaveBiomeDensity(multiplier: 3.5, maxPlacements: nil, edgeMargin: 1),
            .blood:         CaveBiomeDensity(multiplier: 2.8, maxPlacements: nil, edgeMargin: 1),
            .magicLiquid:   CaveBiomeDensity(multiplier: 2.0, maxPlacements: nil, edgeMargin: 1),
            .pitch:         CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
            .oil:           CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .gunpowder:     CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .gold:          CaveBiomeDensity(multiplier: 0.6, maxPlacements: nil, edgeMargin: 1),
            .ice:           CaveBiomeDensity(multiplier: 0.1, maxPlacements: 0, edgeMargin: 2),
            .lava:          CaveBiomeDensity(multiplier: 0.2, maxPlacements: 1, edgeMargin: 2),
        ],
        midDensities: [
            .slime:         CaveBiomeDensity(multiplier: 3.0, maxPlacements: nil, edgeMargin: 1),
            .blood:         CaveBiomeDensity(multiplier: 2.2, maxPlacements: nil, edgeMargin: 1),
            .pitch:         CaveBiomeDensity(multiplier: 1.8, maxPlacements: nil, edgeMargin: 1),
            .oil:           CaveBiomeDensity(multiplier: 1.2, maxPlacements: nil, edgeMargin: 1),
            .gunpowder:     CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .magicLiquid:   CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
            .gold:          CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
            .ice:           CaveBiomeDensity(multiplier: 0.15, maxPlacements: 0, edgeMargin: 2),
        ],
        surfaceDensities: [
            .slime:         CaveBiomeDensity(multiplier: 2.5, maxPlacements: nil, edgeMargin: 1),
            .gold:          CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
            .magicLiquid:   CaveBiomeDensity(multiplier: 1.2, maxPlacements: nil, edgeMargin: 1),
            .ice:           CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .pitch:         CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
            .blood:         CaveBiomeDensity(multiplier: 0.6, maxPlacements: nil, edgeMargin: 1),
            .oil:           CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
        ],
        deepCarve:    (0.32, 0.03, 3, 6, 4),
        midCarve:     (0.30, 0.025, 3, 5, 3),
        surfaceCarve: (0.34, 0.02, 2, 3, 2),
        basinLiquids: [.slime: 32, .blood: 20, .magicLiquid: 15, .oil: 12, .water: 11, .acid: 6, .lava: 4],
        creatureRoster: [
            CreatureRosterEntry(kind: .scuttler, countBudget: 3, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .slimeskimmer, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor", "inSlime"]),
            CreatureRosterEntry(kind: .spitling, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor", "air"]),
            CreatureRosterEntry(kind: .burstback, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor", "air"]),
            CreatureRosterEntry(kind: .turretmoth, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .broodmaw, countBudget: 1, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .cowardmite, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor"]),
        ],
        ambientColor: SIMD3<Float>(0.45, 0.30, 0.50),
        ambientLight: 0.50,
        ambientCelsius: 20,
        hazards: [],
        motifs: ["mushroomCap", "myceliumWeb", "sporeVent"],
        structureKind: .mushroomCap,
        palette: [.slime, .pitch, .gold, .lava, .blood]
    )

    // Level 7 — Ember Shafts
    private static let spec7 = BiomeSpec(
        name: "Ember Shafts",
        bandProportions: (0.40, 0.35, 0.25),
        deepDensities: [
            .lava:          CaveBiomeDensity(multiplier: 4.0, maxPlacements: nil, edgeMargin: 1),
            .acid:          CaveBiomeDensity(multiplier: 3.0, maxPlacements: nil, edgeMargin: 1),
            .gunpowder:     CaveBiomeDensity(multiplier: 2.5, maxPlacements: nil, edgeMargin: 1),
            .pitch:         CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
            .gold:          CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
            .slime:         CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
            .magicLiquid:   CaveBiomeDensity(multiplier: 0.4, maxPlacements: nil, edgeMargin: 1),
            .ice:           CaveBiomeDensity(multiplier: 0.01, maxPlacements: 0, edgeMargin: 2),
        ],
        midDensities: [
            .lava:          CaveBiomeDensity(multiplier: 3.0, maxPlacements: nil, edgeMargin: 1),
            .pitch:         CaveBiomeDensity(multiplier: 2.2, maxPlacements: nil, edgeMargin: 1),
            .oil:           CaveBiomeDensity(multiplier: 2.0, maxPlacements: nil, edgeMargin: 1),
            .gunpowder:     CaveBiomeDensity(multiplier: 1.8, maxPlacements: nil, edgeMargin: 1),
            .acid:          CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .gold:          CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .slime:         CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
            .magicLiquid:   CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
        ],
        surfaceDensities: [
            .lava:          CaveBiomeDensity(multiplier: 2.0, maxPlacements: nil, edgeMargin: 1),
            .gold:          CaveBiomeDensity(multiplier: 1.8, maxPlacements: nil, edgeMargin: 1),
            .ice:           CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
            .slime:         CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .pitch:         CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
            .oil:           CaveBiomeDensity(multiplier: 0.6, maxPlacements: nil, edgeMargin: 1),
            .gunpowder:     CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
            .magicLiquid:   CaveBiomeDensity(multiplier: 0.4, maxPlacements: nil, edgeMargin: 1),
        ],
        deepCarve:    (0.28, 0.03, 4, 4, 5),
        midCarve:     (0.30, 0.025, 3, 3, 4),
        surfaceCarve: (0.34, 0.02, 2, 2, 2),
        basinLiquids: [.lava: 34, .acid: 18, .oil: 15, .blood: 10, .slime: 9, .water: 7, .magicLiquid: 7],
        creatureRoster: [
            CreatureRosterEntry(kind: .basher, countBudget: 1, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .emberwing, countBudget: 2, depthScaling: 1.2, spawnRules: ["validFloor", "nearLava", "air"]),
            CreatureRosterEntry(kind: .spitling, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor", "air"]),
            CreatureRosterEntry(kind: .burstback, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor", "air"]),
            CreatureRosterEntry(kind: .turretmoth, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .chargeshade, countBudget: 1, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .splitwing, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor", "air"]),
            CreatureRosterEntry(kind: .suicidegrub, countBudget: 1, depthScaling: 1.0, spawnRules: ["validFloor"]),
        ],
        ambientColor: SIMD3<Float>(0.80, 0.40, 0.15),
        ambientLight: 0.70,
        ambientCelsius: 35,
        hazards: [],
        motifs: ["basaltColumn", "magmaVein", "ashDune"],
        structureKind: .basaltColumn,
        palette: [.lava, .pitch, .gold, .slime, .acid]
    )

    // Level 8 — Crystal Lab
    private static let spec8 = BiomeSpec(
        name: "Crystal Lab",
        bandProportions: (0.40, 0.35, 0.25),
        deepDensities: [
            .magicLiquid:   CaveBiomeDensity(multiplier: 3.5, maxPlacements: nil, edgeMargin: 1),
            .acid:          CaveBiomeDensity(multiplier: 2.5, maxPlacements: nil, edgeMargin: 1),
            .gunpowder:     CaveBiomeDensity(multiplier: 2.2, maxPlacements: nil, edgeMargin: 1),
            .lava:          CaveBiomeDensity(multiplier: 2.0, maxPlacements: nil, edgeMargin: 1),
            .blood:         CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
            .gold:          CaveBiomeDensity(multiplier: 1.2, maxPlacements: nil, edgeMargin: 1),
            .ice:           CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
            .slime:         CaveBiomeDensity(multiplier: 0.3, maxPlacements: nil, edgeMargin: 1),
        ],
        midDensities: [
            .magicLiquid:   CaveBiomeDensity(multiplier: 3.0, maxPlacements: nil, edgeMargin: 1),
            .acid:          CaveBiomeDensity(multiplier: 2.2, maxPlacements: nil, edgeMargin: 1),
            .gunpowder:     CaveBiomeDensity(multiplier: 2.0, maxPlacements: nil, edgeMargin: 1),
            .pitch:         CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
            .gold:          CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
            .ice:           CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .blood:         CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
            .lava:          CaveBiomeDensity(multiplier: 0.6, maxPlacements: nil, edgeMargin: 1),
        ],
        surfaceDensities: [
            .magicLiquid:   CaveBiomeDensity(multiplier: 2.5, maxPlacements: nil, edgeMargin: 1),
            .gold:          CaveBiomeDensity(multiplier: 2.2, maxPlacements: nil, edgeMargin: 1),
            .ice:           CaveBiomeDensity(multiplier: 2.0, maxPlacements: nil, edgeMargin: 1),
            .slime:         CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            .pitch:         CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
            .oil:           CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
            .acid:          CaveBiomeDensity(multiplier: 0.4, maxPlacements: 1, edgeMargin: 2),
            .lava:          CaveBiomeDensity(multiplier: 0.3, maxPlacements: 1, edgeMargin: 2),
        ],
        deepCarve:    (0.34, 0.025, 4, 3, 4),
        midCarve:     (0.32, 0.02, 3, 2, 3),
        surfaceCarve: (0.32, 0.02, 2, 2, 2),
        basinLiquids: [.magicLiquid: 30, .acid: 18, .water: 12, .blood: 12, .lava: 11, .oil: 9, .slime: 8],
        creatureRoster: [
            CreatureRosterEntry(kind: .bounder, countBudget: 1, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .crystalstalker, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor", "onCeiling", "inCrystal"]),
            CreatureRosterEntry(kind: .spitling, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor", "air"]),
            CreatureRosterEntry(kind: .burstback, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor", "air"]),
            CreatureRosterEntry(kind: .turretmoth, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor"]),
            CreatureRosterEntry(kind: .healmender, countBudget: 1, depthScaling: 1.0, spawnRules: ["validFloor", "air"]),
            CreatureRosterEntry(kind: .cowardmite, countBudget: 2, depthScaling: 1.0, spawnRules: ["validFloor"]),
        ],
        ambientColor: SIMD3<Float>(0.60, 0.50, 0.90),
        ambientLight: 0.80,
        ambientCelsius: 20,
        hazards: [],
        motifs: ["crystalCluster", "resonantChamber", "prismWall"],
        structureKind: .crystalCluster,
        palette: [.gold, .ice, .lava, .pitch, .slime]
    )

    // Ordered roster (index 0 = level 1)
    private static let allSpecs: [BiomeSpec] = [spec1, spec2, spec3, spec4, spec5, spec6, spec7, spec8]

    // MARK: - Public API

    /// The eight named biome configs in roster order (index 0 = level 1).
    public static var biomes: [CaveBiomeConfig] {
        allSpecs.indices.map { level in buildConfig(from: allSpecs[level], height: 128, level: level + 1) }
    }

    /// Number of biome specs in the roster.
    public static let allSpecsCount: Int = allSpecs.count

    /// Returns the biome config for the given level (1-indexed) and world height.
    /// Clamps to roster bounds: level ≤ 1 → spec1; level > 8 → spec8.
    public static func config(forLevel level: Int, height: Int) -> CaveBiomeConfig {
        let clampedLevel = max(1, min(level, allSpecs.count))
        let spec = allSpecs[clampedLevel - 1]
        return buildConfig(from: spec, height: height, level: clampedLevel)
    }

    /// Returns the display name for the given level (1-indexed).
    /// Clamps to roster bounds.
    public static func biomeName(forLevel level: Int) -> String {
        let clampedLevel = max(1, min(level, allSpecs.count))
        return allSpecs[clampedLevel - 1].name
    }

    /// The liquid percentages of the given level's pools and puddles (1-indexed).
    /// Clamps to roster bounds.
    static func basinLiquids(forLevel level: Int) -> [Material: Double] {
        allSpecs[max(1, min(level, allSpecs.count)) - 1].basinLiquids
    }

    /// The temperature of the surroundings in the given level (1-indexed), as
    /// `ThermalCellState.temperature`. Clamps to roster bounds.
    static func ambientTemperature(forLevel level: Int) -> Int16 {
        let clampedLevel = max(1, min(level, allSpecs.count))
        return ThermalCellState.temperature(celsius: allSpecs[clampedLevel - 1].ambientCelsius)
    }

    // MARK: - Private construction

    private static func buildConfig(from spec: BiomeSpec, height: Int, level: Int) -> CaveBiomeConfig {
        let h = height
        let deepProp = spec.bandProportions.deep
        let midProp = spec.bandProportions.mid
        let surfaceProp = spec.bandProportions.surface

        // Compute band heights using integer arithmetic with remainder distribution
        // (favor surface, then mid, then deep — same pattern as defaultForHeight)
        var deepHeight = Int(Double(h) * deepProp)
        var midHeight = Int(Double(h) * midProp)
        var surfaceHeight = Int(Double(h) * surfaceProp)

        let total = deepHeight + midHeight + surfaceHeight
        let remainder = h - total
        // Distribute remainder: surface first, then mid, then deep (bottom-up)
        var idx = 0
        while idx < remainder {
            if idx % 3 == 0 { surfaceHeight += 1 }
            else if idx % 3 == 1 { midHeight += 1 }
            else { deepHeight += 1 }
            idx += 1
        }

        // Row ranges: row 0 = top of world, row h-1 = bottom
        let surfaceTop = 0
        let surfaceBottom = surfaceHeight - 1
        let midTop = surfaceBottom + 1
        let midBottom = midTop + midHeight - 1
        let deepTop = midBottom + 1
        let deepBottom = deepTop + deepHeight - 1

        // Build bands bottom-to-top (deep, mid, surface)
        let deep = CaveBiomeBand(
            name: "\(spec.name) deep",
            rowRange: deepTop...deepBottom,
            densities: spec.deepDensities,
            carveThreshold: spec.deepCarve.threshold,
            carveFrequency: spec.deepCarve.frequency,
            maxPools: spec.deepCarve.maxPools,
            maxPockets: spec.deepCarve.maxPockets,
            maxVeins: spec.deepCarve.maxVeins,
            biomeName: spec.name,
            ambientColor: spec.ambientColor,
            ambientLight: spec.ambientLight,
            structureKind: spec.structureKind
        )

        let mid = CaveBiomeBand(
            name: "\(spec.name) mid",
            rowRange: midTop...midBottom,
            densities: spec.midDensities,
            carveThreshold: spec.midCarve.threshold,
            carveFrequency: spec.midCarve.frequency,
            maxPools: spec.midCarve.maxPools,
            maxPockets: spec.midCarve.maxPockets,
            maxVeins: spec.midCarve.maxVeins,
            biomeName: spec.name,
            ambientColor: spec.ambientColor,
            ambientLight: spec.ambientLight,
            structureKind: spec.structureKind
        )

        let surface = CaveBiomeBand(
            name: "\(spec.name) surface",
            rowRange: surfaceTop...surfaceBottom,
            densities: spec.surfaceDensities,
            carveThreshold: spec.surfaceCarve.threshold,
            carveFrequency: spec.surfaceCarve.frequency,
            maxPools: spec.surfaceCarve.maxPools,
            maxPockets: spec.surfaceCarve.maxPockets,
            maxVeins: spec.surfaceCarve.maxVeins,
            biomeName: spec.name,
            ambientColor: spec.ambientColor,
            ambientLight: spec.ambientLight,
            structureKind: spec.structureKind
        )

        let config = CaveBiomeConfig(bands: [deep, mid, surface], transitionRows: 1, creatureRoster: spec.creatureRoster,
                                     basinLiquids: spec.basinLiquids, ambientCelsius: spec.ambientCelsius)
        // Precondition: bands cover [0, h-1]
        precondition(config.bands.first?.rowRange.upperBound == h - 1 && config.bands.last?.rowRange.lowerBound == 0,
                     "Biome \(spec.name) bands must cover [0, h-1] at height \(h)")
        return config
    }

    // MARK: - BiomeRegistry integration

    /// Production registry built from allSpecs at static init.
    /// Internal access only; tests use @testable import.
    internal static let registry: BiomeRegistry = {
        let entries = allSpecs.map { spec in
            BiomeRegistryEntry(
                displayName: spec.name,
                ambientColor: spec.ambientColor,
                ambientLight: spec.ambientLight,
                ambientCelsius: spec.ambientCelsius,
                hazards: spec.hazards,
                motifs: spec.motifs,
                palette: spec.palette
            )
        }
        validateRegistry(entries)
        return BiomeRegistry(entries: entries)
    }()

    /// Validates that the registry has all biomes from allSpecs and no missing ambient data.
    /// Called once at static init; fatalError if validation fails.
    private static func validateRegistry(_ entries: [BiomeRegistryEntry]) {
        // Construct the registry first, then validate the dictionary
        let dict = Dictionary(entries.map { ($0.displayName, $0) }, uniquingKeysWith: { _, new in new })
        
        // Derive required names from allSpecs to maintain single source of truth
        let requiredNames = allSpecs.map { $0.name }
        for name in requiredNames {
            if dict[name] == nil {
                fatalError("BiomeRegistry validation failed: missing required biome '\(name)'")
            }
        }
        if dict.count != allSpecs.count {
            fatalError("BiomeRegistry validation failed: expected \(allSpecs.count) entries, got \(dict.count) (duplicate roster names)")
        }
    }
}

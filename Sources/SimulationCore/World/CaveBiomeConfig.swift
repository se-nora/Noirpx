/// One entry in a biome's creature roster: which kinds may spawn, their
/// per-run budget, depth scaling, and spawn-rule constraints.
public struct CreatureRosterEntry: Equatable, Sendable {
    /// The creature kind this entry governs.
    public let kind: Creature.Kind
    /// Maximum spawns of this kind per run (before the global entity cap).
    public let countBudget: Int
    /// Multiplier applied per biome band depth (1.0 = uniform).
    public let depthScaling: Double
    /// Spawn rules that restrict placement (e.g., "validFloor", "nearLava", "inSlime", "onCeiling").
    public let spawnRules: [String]

    public init(kind: Creature.Kind, countBudget: Int, depthScaling: Double = 1.0, spawnRules: [String] = ["validFloor"]) {
        precondition(countBudget >= 0, "countBudget must be >= 0")
        precondition(depthScaling > 0, "depthScaling must be > 0")
        self.kind = kind
        self.countBudget = countBudget
        self.depthScaling = depthScaling
        self.spawnRules = spawnRules
    }
}

/// Vertical biome bands covering [0, height-1], stored bottom-to-top.
public struct CaveBiomeConfig: Equatable, Sendable {
    /// Bands in bottom-to-top order: bands[0] = bottom (high gy), bands[last] = top (low gy).
    public let bands: [CaveBiomeBand]
    /// Number of transition rows at each band boundary (1 or 2).
    public let transitionRows: Int
    /// Creature roster for this biome config.
    public let creatureRoster: [CreatureRosterEntry]

    public init(bands: [CaveBiomeBand], transitionRows: Int = 1, creatureRoster: [CreatureRosterEntry] = []) {
        precondition(bands.count >= 1, "at least one band required")
        if bands.count >= 2 {
            for i in 0..<(bands.count - 1) {
                precondition(bands[i].rowRange.lowerBound == bands[i + 1].rowRange.upperBound + 1,
                             "Bands must be contiguous: \(bands[i].name) starts at \(bands[i].rowRange.lowerBound), \(bands[i+1].name) ends at \(bands[i+1].rowRange.upperBound)")
            }
        }
        self.bands = bands
        self.transitionRows = max(1, min(2, transitionRows))
        self.creatureRoster = creatureRoster
    }

    /// Creates the default three-band configuration for the given world height.
    /// Roughly bottom 1/3 deep, middle 1/3 underground, top 1/3 surface.
    public static func defaultForHeight(_ height: Int) -> CaveBiomeConfig {
        let h = height
        let third = h / 3
        let remainder = h % 3

        let surfaceExtra = remainder >= 1 ? 1 : 0
        let undergroundExtra = remainder == 2 ? 1 : 0
        let deepExtra = 0

        let surfaceHeight = third + surfaceExtra
        let undergroundHeight = third + undergroundExtra
        let deepHeight = third + deepExtra

        let surfaceTop = 0
        let surfaceBottom = surfaceHeight - 1
        let undergroundTop = surfaceBottom + 1
        let undergroundBottom = undergroundTop + undergroundHeight - 1
        let deepTop = undergroundBottom + 1
        let deepBottom = deepTop + deepHeight - 1

        let deep = CaveBiomeBand(
            name: "deep",
            rowRange: deepTop...deepBottom,
            densities: [
                .lava: CaveBiomeDensity(multiplier: 2.0, maxPlacements: nil, edgeMargin: 1),
                .acid: CaveBiomeDensity(multiplier: 1.8, maxPlacements: nil, edgeMargin: 1),
                .gunpowder: CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
                .magicLiquid: CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
                .gold: CaveBiomeDensity(multiplier: 1.3, maxPlacements: nil, edgeMargin: 1),
                .slime: CaveBiomeDensity(multiplier: 0.3, maxPlacements: nil, edgeMargin: 1),
                .ice: CaveBiomeDensity(multiplier: 0.1, maxPlacements: 0, edgeMargin: 2),
                .blood: CaveBiomeDensity(multiplier: 0.7, maxPlacements: nil, edgeMargin: 1),
                .pitch: CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
                .oil: CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            ],
            carveThreshold: 0.36,
            carveFrequency: 0.03,
            maxPools: 4,
            maxPockets: 4,
            maxVeins: 4
        )

        let underground = CaveBiomeBand(
            name: "underground",
            rowRange: undergroundTop...undergroundBottom,
            densities: [
                .slime: CaveBiomeDensity(multiplier: 1.8, maxPlacements: nil, edgeMargin: 1),
                .blood: CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
                .pitch: CaveBiomeDensity(multiplier: 1.2, maxPlacements: nil, edgeMargin: 1),
                .oil: CaveBiomeDensity(multiplier: 1.2, maxPlacements: nil, edgeMargin: 1),
                .gold: CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
                .ice: CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
                .lava: CaveBiomeDensity(multiplier: 0.7, maxPlacements: nil, edgeMargin: 1),
                .acid: CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
                .gunpowder: CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
                .magicLiquid: CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
            ],
            carveThreshold: 0.32,
            carveFrequency: 0.025,
            maxPools: 3,
            maxPockets: 5,
            maxVeins: 3
        )

        let surface = CaveBiomeBand(
            name: "surface",
            rowRange: surfaceTop...surfaceBottom,
            densities: [
                .gold: CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
                .ice: CaveBiomeDensity(multiplier: 2.0, maxPlacements: nil, edgeMargin: 1),
                .slime: CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
                .lava: CaveBiomeDensity(multiplier: 0.2, maxPlacements: 1, edgeMargin: 2),
                .acid: CaveBiomeDensity(multiplier: 0.1, maxPlacements: 0, edgeMargin: 2),
                .gunpowder: CaveBiomeDensity(multiplier: 0.3, maxPlacements: nil, edgeMargin: 1),
                .magicLiquid: CaveBiomeDensity(multiplier: 0.2, maxPlacements: 1, edgeMargin: 2),
                .blood: CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
                .pitch: CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
                .oil: CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
            ],
            carveThreshold: 0.35,
            carveFrequency: 0.02,
            maxPools: 2,
            maxPockets: 3,
            maxVeins: 2
        )

        let config = CaveBiomeConfig(bands: [deep, underground, surface], transitionRows: 1)
        precondition(config.bands.first?.rowRange.upperBound == h - 1 && config.bands.last?.rowRange.lowerBound == 0,
                     "Bands must cover [0, h-1]")
        return config
    }

    /// Creates a collapsed-mine biome configuration for deeper levels.
    /// Bottom-to-top bands: collapsed mine deep (lava/acid/gunpowder dominant),
    /// collapsed mine mid (pitch/oil/slime), collapsed mine surface (rock with ice/gold).
    /// Carve thresholds lowered (more open caves) → more hazardous traversal.
    public static func collapsedMine(height: Int) -> CaveBiomeConfig {
        let h = height
        let third = h / 3
        let remainder = h % 3

        let surfaceExtra = remainder >= 1 ? 1 : 0
        let undergroundExtra = remainder == 2 ? 1 : 0
        let deepExtra = 0

        let surfaceHeight = third + surfaceExtra
        let undergroundHeight = third + undergroundExtra
        let deepHeight = third + deepExtra

        let surfaceTop = 0
        let surfaceBottom = surfaceHeight - 1
        let undergroundTop = surfaceBottom + 1
        let undergroundBottom = undergroundTop + undergroundHeight - 1
        let deepTop = undergroundBottom + 1
        let deepBottom = deepTop + deepHeight - 1

        let deep = CaveBiomeBand(
            name: "collapsed mine deep",
            rowRange: deepTop...deepBottom,
            densities: [
                .lava: CaveBiomeDensity(multiplier: 3.5, maxPlacements: nil, edgeMargin: 1),
                .acid: CaveBiomeDensity(multiplier: 3.0, maxPlacements: nil, edgeMargin: 1),
                .gunpowder: CaveBiomeDensity(multiplier: 2.5, maxPlacements: nil, edgeMargin: 1),
                .slime: CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
                .gold: CaveBiomeDensity(multiplier: 0.6, maxPlacements: nil, edgeMargin: 1),
                .ice: CaveBiomeDensity(multiplier: 0.05, maxPlacements: 0, edgeMargin: 2),
            ],
            carveThreshold: 0.30,
            carveFrequency: 0.04,
            maxPools: 6,
            maxPockets: 8,
            maxVeins: 6
        )

        let mid = CaveBiomeBand(
            name: "collapsed mine mid",
            rowRange: undergroundTop...undergroundBottom,
            densities: [
                .pitch: CaveBiomeDensity(multiplier: 3.0, maxPlacements: nil, edgeMargin: 1),
                .oil: CaveBiomeDensity(multiplier: 2.5, maxPlacements: nil, edgeMargin: 1),
                .slime: CaveBiomeDensity(multiplier: 2.0, maxPlacements: nil, edgeMargin: 1),
                .blood: CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
                .acid: CaveBiomeDensity(multiplier: 0.6, maxPlacements: nil, edgeMargin: 1),
                .lava: CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
                .gold: CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
            ],
            carveThreshold: 0.34,
            carveFrequency: 0.03,
            maxPools: 5,
            maxPockets: 6,
            maxVeins: 4
        )

        let surface = CaveBiomeBand(
            name: "collapsed mine surface",
            rowRange: surfaceTop...surfaceBottom,
            densities: [
                .ice: CaveBiomeDensity(multiplier: 2.5, maxPlacements: nil, edgeMargin: 1),
                .gold: CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
                .slime: CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
                .lava: CaveBiomeDensity(multiplier: 0.4, maxPlacements: 2, edgeMargin: 2),
                .acid: CaveBiomeDensity(multiplier: 0.3, maxPlacements: 1, edgeMargin: 2),
                .pitch: CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
                .oil: CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
            ],
            carveThreshold: 0.32,
            carveFrequency: 0.025,
            maxPools: 3,
            maxPockets: 4,
            maxVeins: 3
        )

        let config = CaveBiomeConfig(bands: [deep, mid, surface], transitionRows: 1)
        precondition(config.bands.first?.rowRange.upperBound == h - 1 && config.bands.last?.rowRange.lowerBound == 0,
                     "Bands must cover [0, h-1]")
        return config
    }
}

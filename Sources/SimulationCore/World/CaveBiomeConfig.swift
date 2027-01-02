import simd

/// Vertical biome bands covering [0, height-1], stored bottom-to-top.
public struct CaveBiomeConfig: Equatable, Sendable {
    /// Bands in bottom-to-top order: bands[0] = bottom (high gy), bands[last] = top (low gy).
    public let bands: [CaveBiomeBand]
    /// Number of transition rows at each band boundary (1 or 2).
    public let transitionRows: Int
    /// Creature roster for this biome config.
    public let creatureRoster: [CreatureRosterEntry]
    /// How likely a pool or puddle of this biome holds each liquid, relative to
    /// the other liquids: 0 is never, a liquid not listed has `unlistedBasinChance`.
    public let basinLiquids: [Material: Double]
    /// Temperature of the cave's surroundings in °C.
    public let ambientCelsius: Int
    /// Gives a new liquid a place in every biome that does not list it.
    public static let unlistedBasinChance = 5.0

    public init(bands: [CaveBiomeBand], transitionRows: Int = 1, creatureRoster: [CreatureRosterEntry] = [],
                basinLiquids: [Material: Double] = [:], ambientCelsius: Int = 20) {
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
        self.basinLiquids = basinLiquids
        self.ambientCelsius = ambientCelsius
    }

    func basinChance(of liquid: Material) -> Double {
        basinLiquids[liquid] ?? Self.unlistedBasinChance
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

        let defaultEntry = BiomeRegistry.defaultEntry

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
                .denseRock: CaveBiomeDensity(multiplier: 2.5, maxPlacements: nil, edgeMargin: 1),
                .volcanicRock: CaveBiomeDensity(multiplier: 2.0, maxPlacements: nil, edgeMargin: 1),
                .metal: CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
                .glass: CaveBiomeDensity(multiplier: 0.3, maxPlacements: nil, edgeMargin: 1),
            ],
            carveThreshold: 0.36,
            carveFrequency: 0.03,
            maxPools: 4,
            maxPockets: 4,
            maxVeins: 4,
            biomeName: defaultEntry.displayName,
            ambientColor: defaultEntry.ambientColor,
            ambientLight: defaultEntry.ambientLight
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
                .sandstone: CaveBiomeDensity(multiplier: 2.0, maxPlacements: nil, edgeMargin: 1),
                .coal: CaveBiomeDensity(multiplier: 0.6, maxPlacements: nil, edgeMargin: 1),
            ],
            carveThreshold: 0.32,
            carveFrequency: 0.025,
            maxPools: 3,
            maxPockets: 5,
            maxVeins: 3,
            biomeName: defaultEntry.displayName,
            ambientColor: defaultEntry.ambientColor,
            ambientLight: defaultEntry.ambientLight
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
                .topsoil: CaveBiomeDensity(multiplier: 2.5, maxPlacements: nil, edgeMargin: 1),
                .permafrost: CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
                .wood: CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
            ],
            carveThreshold: 0.35,
            carveFrequency: 0.02,
            maxPools: 2,
            maxPockets: 3,
            maxVeins: 2,
            biomeName: defaultEntry.displayName,
            ambientColor: defaultEntry.ambientColor,
            ambientLight: defaultEntry.ambientLight
        )

        let config = CaveBiomeConfig(bands: [deep, underground, surface], transitionRows: 1,
                                     basinLiquids: CaveBiomeRoster.basinLiquids(forLevel: 1))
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

        guard let collapsedEntry = CaveBiomeRoster.registry.entry(for: "Collapsed Mine") else {
            fatalError("Collapsed Mine biome not found in registry")
        }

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
            maxVeins: 6,
            biomeName: "Collapsed Mine",
            ambientColor: collapsedEntry.ambientColor,
            ambientLight: collapsedEntry.ambientLight
        )

        let mid = CaveBiomeBand(
            name: "collapsed mine mid",
            rowRange: undergroundTop...undergroundBottom,
            densities: [
                .pitch: CaveBiomeDensity(multiplier: 3.0, maxPlacements: nil, edgeMargin: 1),
                .oil: CaveBiomeDensity(multiplier: 2.5, maxPlacements: nil, edgeMargin: 1),
                .slime: CaveBiomeDensity(multiplier: 2.0, maxPlacements: nil, edgeMargin: 1),
                .acid: CaveBiomeDensity(multiplier: 0.6, maxPlacements: nil, edgeMargin: 1),
                .lava: CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
                .gold: CaveBiomeDensity(multiplier: 1.0, maxPlacements: nil, edgeMargin: 1),
                .blood: CaveBiomeDensity(multiplier: 1.5, maxPlacements: nil, edgeMargin: 1),
            ],
            carveThreshold: 0.34,
            carveFrequency: 0.03,
            maxPools: 5,
            maxPockets: 6,
            maxVeins: 4,
            biomeName: "Collapsed Mine",
            ambientColor: collapsedEntry.ambientColor,
            ambientLight: collapsedEntry.ambientLight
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
            maxVeins: 3,
            biomeName: "Collapsed Mine",
            ambientColor: collapsedEntry.ambientColor,
            ambientLight: collapsedEntry.ambientLight
        )

        let config = CaveBiomeConfig(bands: [deep, mid, surface], transitionRows: 1,
                                     basinLiquids: CaveBiomeRoster.basinLiquids(forLevel: 2))
        precondition(config.bands.first?.rowRange.upperBound == h - 1 && config.bands.last?.rowRange.lowerBound == 0,
                     "Bands must cover [0, h-1]")
        return config
    }

    /// Returns the interpolated ambient color and light for the given world row.
    /// - Row 0 = top of world. Bands ordered deep→surface (increasing row): bands[0] = deep (highest row indices), bands[last] = surface (lowest row indices).
    /// - `transitionRows` (1 or 2) = blend rows on each side of boundary.
    /// - Transition zone for boundary `shallowerBand (above) → deeperBand (below)` is `[shallowerBand.rowRange.upper - transitionRows + 1 … shallowerBand.rowRange.upper + transitionRows - 1]` centered on `boundary = shallowerBand.rowRange.upper`.
    ///   - `transitionRows = 1`: zone = `[boundary, boundary]` (single row). Returns `shallowerBand` ambient (boundary assigned to upper band). No divide-by-zero.
    ///   - `transitionRows = 2`: zone = `[boundary-1, boundary, boundary+1]` (3 rows). Row `boundary-1` (shallower side) → `t=0` → shallower band. Row `boundary+1` (deeper side) → `t=1` → deeper band. Row `boundary` → `t=0.5` → 50/50 blend.
    /// - Interpolation factor `t` (when `transitionRows >= 2`): `t = (r - transitionStart) / (transitionEnd - transitionStart)` where `transitionStart = boundary - transitionRows + 1`, `transitionEnd = boundary + transitionRows - 1`. `t=0` at shallow side → shallower band; `t=1` at deep side → deeper band.
    /// - Blend: `mix(shallower, deeper, t) = shallower * (1-t) + deeper * t` per component for `SIMD3<Float>`, scalar for `Float`.
    /// - Rows outside zones → that band's ambient.
    /// - Single band config → that band's ambient for all rows.
    /// - Out-of-range rows (row < 0 or row >= height) → clamp to nearest band (row < 0 → surface band; row >= height → deep band).
    /// - No registry lookup at query time — ambient stored on bands at `buildConfig` time.
    public func ambientAt(row: Int) -> (SIMD3<Float>, Float) {
        let height = (bands.first?.rowRange.upperBound ?? 0) + 1

        // Out-of-range rows: clamp semantically to surface/deep band before interpolation
        if row < 0 {
            // row < 0 → surface band (topmost band)
            let surfaceBand = bands.last!
            return (surfaceBand.ambientColor, surfaceBand.ambientLight)
        }
        if row >= height {
            // row >= height → deep band (bottommost band)
            let deepBand = bands[0]
            return (deepBand.ambientColor, deepBand.ambientLight)
        }

        let clampedRow = row // now guaranteed 0 <= row < height

        if bands.count == 1 {
            let band = bands[0]
            return (band.ambientColor, band.ambientLight)
        }

        // Iterate boundaries from SHALLOW to DEEP (surface→deep), since bands are stored bottom-to-top (deep→surface).
        // bands[last] = surface (shallowest), bands[0] = deep (deepest).
        // We check boundaries from top to bottom so shallower band takes precedence.
        for i in stride(from: bands.count - 1, to: 0, by: -1) {
            let shallower = bands[i]     // bands[i] is shallower (closer to surface)
            let deeper = bands[i - 1]    // bands[i-1] is deeper
            let boundary = shallower.rowRange.upperBound

            let transitionStart = boundary - transitionRows + 1
            let transitionEnd = boundary + transitionRows - 1

            if clampedRow >= transitionStart && clampedRow <= transitionEnd {
                // In transition zone
                if transitionRows == 1 {
                    // Single row zone: return shallower band ambient
                    return (shallower.ambientColor, shallower.ambientLight)
                } else {
                    // transitionRows == 2: three-row blend
                    let t = Float(clampedRow - transitionStart) / Float(transitionEnd - transitionStart)
                    let color = shallower.ambientColor * (1 - t) + deeper.ambientColor * t
                    let light = shallower.ambientLight * (1 - t) + deeper.ambientLight * t
                    return (color, light)
                }
            } else if clampedRow < transitionStart {
                // Row is in shallower band (above transition zone)
                return (shallower.ambientColor, shallower.ambientLight)
            }
            // Otherwise continue to check next boundary (row is deeper)
        }

        // Row is in or below the deepest band
        let deepest = bands[0]
        return (deepest.ambientColor, deepest.ambientLight)
    }
}

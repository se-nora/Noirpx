import simd

/// One vertical biome band.
public struct CaveBiomeBand: Equatable, Sendable {
    public let name: String
    /// Inclusive grid rows [min, max]; row 0 = top of world.
    public let rowRange: ClosedRange<Int>
    /// Per-material density multipliers, caps, and edge margins.
    public let densities: [Material: CaveBiomeDensity]
    public let carveThreshold: Double
    public let carveFrequency: Double
    public let maxPools: Int
    public let maxPockets: Int
    public let maxVeins: Int
    /// Canonical biome name for registry lookup (e.g., "Mossy Surface").
    /// Distinct from `name` which is band-specific (e.g., "Mossy Surface deep").
    public let biomeName: String
    /// Ambient color (linear sRGB) — canonical roster-derived data.
    /// For roster biomes, set explicitly from BiomeSpec fields at buildConfig time.
    /// For synthetic bands, defaults to BiomeRegistry.defaultEntry values.
    public let ambientColor: SIMD3<Float>
    /// Ambient light level (0–1) — canonical roster-derived data.
    /// For roster biomes, set explicitly from BiomeSpec fields at buildConfig time.
    /// For synthetic bands, defaults to BiomeRegistry.defaultEntry values.
    public let ambientLight: Float
    /// The themed structure generation stamps into this band's rock; nil for none.
    public let structureKind: CaveStructureKind?

    public init(
        name: String,
        rowRange: ClosedRange<Int>,
        densities: [Material: CaveBiomeDensity] = [:],
        carveThreshold: Double = 0.42,
        carveFrequency: Double = 0.07,
        maxPools: Int = 0,
        maxPockets: Int = 0,
        maxVeins: Int = 0,
        biomeName: String = "Default",
        ambientColor: SIMD3<Float> = BiomeRegistry.defaultEntry.ambientColor,
        ambientLight: Float = BiomeRegistry.defaultEntry.ambientLight,
        structureKind: CaveStructureKind? = nil
    ) {
        precondition(ambientLight >= 0 && ambientLight <= 1, "ambientLight must be in [0, 1]")
        self.name = name
        self.rowRange = rowRange
        self.densities = densities
        self.carveThreshold = carveThreshold
        self.carveFrequency = carveFrequency
        self.maxPools = maxPools
        self.maxPockets = maxPockets
        self.maxVeins = maxVeins
        self.biomeName = biomeName
        self.ambientColor = ambientColor
        self.ambientLight = ambientLight
        self.structureKind = structureKind
    }
}

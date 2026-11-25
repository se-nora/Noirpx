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

    public init(
        name: String,
        rowRange: ClosedRange<Int>,
        densities: [Material: CaveBiomeDensity] = [:],
        carveThreshold: Double = 0.42,
        carveFrequency: Double = 0.07,
        maxPools: Int = 0,
        maxPockets: Int = 0,
        maxVeins: Int = 0
    ) {
        self.name = name
        self.rowRange = rowRange
        self.densities = densities
        self.carveThreshold = carveThreshold
        self.carveFrequency = carveFrequency
        self.maxPools = maxPools
        self.maxPockets = maxPockets
        self.maxVeins = maxVeins
    }
}

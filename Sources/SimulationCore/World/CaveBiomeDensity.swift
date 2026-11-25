/// Per-material density within a biome band.
public struct CaveBiomeDensity: Equatable, Sendable {
    /// Multiplier applied to base placement probability (> 0).
    public let multiplier: Double
    /// Optional placement cap (nil = no cap; 0 = never place).
    public let maxPlacements: Int?
    /// Cells from band edge where placement is skipped.
    public let edgeMargin: Int

    public init(multiplier: Double = 1.0, maxPlacements: Int? = nil, edgeMargin: Int = 0) {
        precondition(multiplier > 0, "multiplier must be > 0")
        self.multiplier = multiplier
        self.maxPlacements = maxPlacements
        self.edgeMargin = edgeMargin
    }
}

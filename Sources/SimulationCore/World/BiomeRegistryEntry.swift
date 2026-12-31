/// BiomeRegistryEntry — a single biome registry entry.
/// Public API for host code and tests.
import Foundation
import simd

/// A single biome registry entry.
public struct BiomeRegistryEntry: Equatable, Sendable {
    public let displayName: String
    public let ambientColor: SIMD3<Float>
    public let ambientLight: Float
    /// Temperature of the biome's surroundings in °C.
    public let ambientCelsius: Int
    public let hazards: [BiomeHazard.Kind]
    public let motifs: [String]
    public let palette: [Material]

    public init(
        displayName: String,
        ambientColor: SIMD3<Float>,
        ambientLight: Float,
        ambientCelsius: Int,
        hazards: [BiomeHazard.Kind],
        motifs: [String],
        palette: [Material]
    ) {
        precondition(ambientLight >= 0.0 && ambientLight <= 1.0, "ambientLight must be in 0…1")
        self.displayName = displayName
        self.ambientColor = ambientColor
        self.ambientLight = ambientLight
        self.ambientCelsius = ambientCelsius
        self.hazards = hazards
        self.motifs = motifs
        self.palette = palette
    }
}

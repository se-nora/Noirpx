/// BiomeRegistry — unified lookup for biome ambient, hazards, motifs, and palette.
/// Keyed by biome canonical name (e.g., "Mossy Surface", "Collapsed Mine").
/// Public API for host code and tests.
import Foundation
import simd

/// Registry of biome entries, keyed by canonical biome name.
public struct BiomeRegistry: Equatable, Sendable {
    private let entries: [String: BiomeRegistryEntry]

    /// Creates a registry from entries. Last entry wins on duplicate keys.
    public init(entries: [BiomeRegistryEntry]) {
        var dict: [String: BiomeRegistryEntry] = [:]
        for entry in entries {
            dict[entry.displayName] = entry
        }
        self.entries = dict
    }

    /// Creates a registry from a name-to-entry dictionary.
    /// The dictionary's keys are used directly (no displayName override).
    public init(entries: [String: BiomeRegistryEntry]) {
        self.entries = entries
    }

    /// Looks up an entry by biome name. Fail-closed: returns nil for unknown names.
    public func entry(for name: String) -> BiomeRegistryEntry? {
        entries[name]
    }

    /// Looks up an entry by band's biomeName field.
    public func entry(for band: CaveBiomeBand) -> BiomeRegistryEntry? {
        entries[band.biomeName]
    }

    /// All registered biome names, sorted alphabetically.
    public var allBiomeNames: [String] {
        entries.keys.sorted()
    }

    /// Fallback entry for synthetic bands (e.g., defaultForHeight).
    public static let defaultEntry = BiomeRegistryEntry(
        displayName: "Default",
        ambientColor: SIMD3<Float>(0.5, 0.5, 0.5),
        ambientLight: 0.5,
        ambientCelsius: 20,
        hazards: [],
        motifs: [],
        palette: [.lava, .gold, .slime, .pitch, .ice]
    )
}

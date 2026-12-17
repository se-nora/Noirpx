/// BiomeRegistry — unified lookup for biome ambient, hazards, motifs, and palette.
/// Keyed by biome canonical name (e.g., "Mossy Surface", "Collapsed Mine").
/// Internal to SimulationCore; tests use @testable import.
import Foundation
import simd

/// Registry of biome entries, keyed by canonical biome name.
internal struct BiomeRegistry: Equatable, Sendable {

    /// A single biome registry entry.
    struct Entry: Equatable, Sendable {
        let displayName: String
        let ambientColor: SIMD3<Float>
        let ambientLight: Float
        let hazards: [BiomeHazard.Kind]
        let motifs: [String]
        let palette: [Material]

        init(
            displayName: String,
            ambientColor: SIMD3<Float>,
            ambientLight: Float,
            hazards: [BiomeHazard.Kind],
            motifs: [String],
            palette: [Material]
        ) {
            precondition(ambientLight >= 0.0 && ambientLight <= 1.0, "ambientLight must be in 0…1")
            self.displayName = displayName
            self.ambientColor = ambientColor
            self.ambientLight = ambientLight
            self.hazards = hazards
            self.motifs = motifs
            self.palette = palette
        }
    }

    private let entries: [String: Entry]

    /// Creates a registry from entries. Last entry wins on duplicate keys.
    init(entries: [Entry]) {
        var dict: [String: Entry] = [:]
        for entry in entries {
            dict[entry.displayName] = entry
        }
        self.entries = dict
    }

    /// Looks up an entry by biome name. Fail-closed: returns nil for unknown names.
    func entry(for name: String) -> Entry? {
        entries[name]
    }

    /// Looks up an entry by band's biomeName field.
    func entry(for band: CaveBiomeBand) -> Entry? {
        entries[band.biomeName]
    }

    /// All registered biome names, sorted alphabetically.
    var allBiomeNames: [String] {
        entries.keys.sorted()
    }

    /// Fallback entry for synthetic bands (e.g., defaultForHeight).
    static let defaultEntry = Entry(
        displayName: "Default",
        ambientColor: SIMD3<Float>(0.5, 0.5, 0.5),
        ambientLight: 0.5,
        hazards: [],
        motifs: [],
        palette: [.lava, .gold, .slime, .pitch, .ice]
    )
}

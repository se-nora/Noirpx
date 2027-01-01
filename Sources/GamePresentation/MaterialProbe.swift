import SimulationCore

public extension SimulationCore.Material {
    /// Presentation-only display name for HUD labels; empty reads "Empty" (unlike wandName "Erase").
    var materialName: String {
        self == .empty ? "Empty" : wandName
    }
}

/// Describes the material at a world cell of a published snapshot for the hover
/// label: its name and the cell's temperature, "Lava (1100°C)". An empty cell
/// reads the ambient temperature of its biome, "Empty (-5°C)".
public enum MaterialProbe {
    /// Nil for a position outside the world.
    public static func label(at position: CellPosition, in snapshot: SimulationSnapshot) -> String? {
        guard let material = try? snapshot.material(at: position),
              let temperatureCelsius = try? snapshot.temperatureCelsius(at: position) else { return nil }
        return label(for: material, temperatureCelsius: temperatureCelsius)
    }

    /// The temperature is rounded to whole degrees.
    public static func label(for material: SimulationCore.Material, temperatureCelsius: Double) -> String {
        "\(material.materialName) (\(Int(temperatureCelsius.rounded()))°C)"
    }
}

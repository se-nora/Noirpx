import SimulationCore

/// Drawable brush materials and their macOS keyboard shortcuts (`1`–`9`, `0`).
/// Derived automatically from `SimulationCore.Material.allCases`, so new cases
/// added to the `Material` enum become drawable without any code changes here.
public enum MaterialBrush {
    /// All drawable materials in stable `Material` rawValue order.
    /// `.empty` is excluded because it is the erase action, not a brush.
    public static let drawable: [SimulationCore.Material] = SimulationCore.Material.allCases.filter { $0 != .empty }

    /// Title for a drawable material (reuses the wand name of the material).
    public static func title(for material: SimulationCore.Material) -> String {
        material.wandName
    }

    /// Title for the erase button.
    public static let eraseTitle = "Erase"

    /// Title for the explosion brush button.
    public static let explosionTitle = "Explosion"

    /// Keyboard shortcut character for a drawable material.
    /// The first ten materials in `drawable` order get '1'..'9' and '0';
    /// materials beyond the tenth get no single-key shortcut.
    public static func shortcutCharacter(for material: SimulationCore.Material) -> Character? {
        guard let index = drawable.firstIndex(of: material) else { return nil }
        if index < 9 { return Character(String(index + 1)) }
        if index == 9 { return "0" }
        return nil
    }

    /// The drawable material whose shortcut is `character`, or nil.
    public static func material(forShortcut character: Character) -> SimulationCore.Material? {
        drawable.first { shortcutCharacter(for: $0) == character }
    }
}

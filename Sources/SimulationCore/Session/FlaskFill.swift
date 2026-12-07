/// A filled flask as loot: one liquid and its cell count. A creature can carry
/// one (`CreatureSpecies.carriedFlask`), and a flask loot drop holds one.
/// Collecting it pours the cells into the player's `Flask`; overflow is lost.
public struct FlaskFill: Equatable, Sendable {
    /// The liquid inside; must satisfy `Flask.isCollectible`.
    public let material: Material
    /// Number of liquid cells inside.
    public let cells: Int

    public init(material: Material, cells: Int) {
        self.material = material
        self.cells = cells
    }
}

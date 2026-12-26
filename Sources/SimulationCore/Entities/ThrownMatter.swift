/// The materials one throw may take out of the grid. Raw values are saved.
public enum ThrownMatter: UInt8, Sendable {
    /// Water and oil.
    case liquid = 0
    case sand = 1

    func contains(_ material: Material) -> Bool {
        switch self {
        case .liquid: return material == .water || material == .oil
        case .sand: return material == .sand
        }
    }
}

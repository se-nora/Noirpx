/// Per-tile movement cost by terrain class. A step pays the cost of the tile it
/// enters.
public struct PathCostTable: Sendable, Equatable {
    public let liquidSurcharge: Int
    public let damagingSurcharge: Int

    public static let standard = PathCostTable(liquidSurcharge: 2, damagingSurcharge: 9)

    /// Table for a movement mode. Every mode uses `standard` today.
    public static func table(for mode: CreatureSpecies.MovementMode) -> PathCostTable {
        switch mode {
        case .ground, .hopper, .flyer, .swimmer, .climber, .burrower:
            return .standard
        }
    }

    /// Cost multiplier of a tile, or nil for a wall.
    public func tileCost(_ terrain: PathTerrainClass) -> Int? {
        switch terrain {
        case .open: return 1
        case .liquid: return 1 + liquidSurcharge
        case .damaging: return 1 + damagingSurcharge
        case .blocking: return nil
        }
    }
}

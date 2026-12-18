/// What a navigation tile, or one of its cells, means to the pathfinder.
///
/// Raw values are in hazard order, so the class of a passable tile is the maximum
/// over its open cells.
public enum PathTerrainClass: UInt8, Sendable, Comparable, CaseIterable {
    case open, liquid, damaging, blocking

    public init(_ material: Material) {
        switch material {
        case .solid, .sand, .pitch, .ice, .gunpowder, .gold, .sanctuaryWall, .crystal,
             .topsoil, .sandstone, .denseRock, .volcanicRock, .permafrost, .coal, .wood, .metal, .glass,
             .corpse, .bone, .ash:
            self = .blocking
        case .water, .oil, .blood, .slime, .magicLiquid:
            self = .liquid
        case .lava, .acid, .fire:
            self = .damaging
        case .empty, .steam:
            self = .open
        }
    }

    public static func < (lhs: PathTerrainClass, rhs: PathTerrainClass) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

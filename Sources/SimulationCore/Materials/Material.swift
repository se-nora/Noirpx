/// Stable material identifiers used by the simulation and its snapshots.
public enum Material: UInt8, CaseIterable, Sendable {
    case empty = 0
    case solid = 1
    case sand = 2
    case water = 3
    case fire = 4
    case pitch = 5
    case oil = 6
    case steam = 7
    case lava = 8
    case acid = 9
    case blood = 10
    case slime = 11
    case ice = 12
    case gunpowder = 13
    case gold = 14
    case magicLiquid = 15
    case sanctuaryWall = 16
    case crystal = 17
    case corpse = 18
    case bone = 19
    case ash = 20

    /// Whether this material cannot be destroyed by paint, dig, or explosion.
    /// Only `sanctuaryWall` is indestructible.
    public var isIndestructible: Bool {
        switch self {
        case .sanctuaryWall: return true
        default: return false
        }
    }

    /// Hardness of this material (used by burrowing creatures to decide if they
    /// can excavate it). Higher values require more digPower.
    public var hardness: Int {
        switch self {
        case .crystal: return 255
        default: return MaterialBehavior.forMaterial(self).hardness
        }
    }

    /// True for materials the worm traverses without excavating (hardness 0).
    public static func isPassThrough(_ material: Material) -> Bool {
        switch material {
        case .fire, .steam: return true
        default: return false
        }
    }

    /// True for powder materials (sand, gunpowder, gold, corpse, bone, ash) that slide diagonally
    /// and participate in pressure-based horizontal spread.
    public var isPowder: Bool {
        switch self {
        case .sand, .gunpowder, .gold, .corpse, .bone, .ash: return true
        default: return false
        }
    }

    /// True for terrain materials the worm can excavate with the given digPower.
    /// Terrain = `blocksCharacter`, not pass-through, not indestructible,
    /// hardness > 0 and <= digPower.
    public static func isDiggable(_ material: Material, digPower: Int) -> Bool {
        guard material != .empty else { return false }
        guard !Material.isPassThrough(material) else { return false }
        guard material.blocksCharacter else { return false }
        guard !material.isIndestructible else { return false }
        let h = material.hardness
        return h > 0 && h <= digPower
    }

    public var blocksCharacter: Bool {
        switch self {
        case .solid, .sand, .pitch, .ice, .gunpowder, .gold, .sanctuaryWall, .crystal,
             .corpse, .bone, .ash: return true
        case .empty, .water, .fire, .oil, .steam, .lava, .acid, .blood, .slime, .magicLiquid: return false
        }
    }

    /// Canonical asset name for this material (single source of truth for audio keys).
    /// Preserves camelCase for `magicLiquid` and `sanctuaryWall` to match goal literals.
    public var assetName: String {
        switch self {
        case .solid: return "rock"
        case .magicLiquid: return "magicLiquid"
        case .sanctuaryWall: return "sanctuaryWall"
        default: return String(describing: self)
        }
    }
}

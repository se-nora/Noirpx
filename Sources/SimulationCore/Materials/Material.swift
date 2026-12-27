/// Stable material identifiers used by the simulation and its snapshots.
public enum Material: UInt8, CaseIterable, Sendable, Codable {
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
    case topsoil = 21
    case sandstone = 22
    case denseRock = 23
    case volcanicRock = 24
    case permafrost = 25
    case coal = 26
    case wood = 27
    case metal = 28
    case glass = 29

    /// Whether this material cannot be destroyed by paint, dig, or explosion.
    /// Only `sanctuaryWall` is indestructible.
    public var isIndestructible: Bool { properties.tags.contains(.indestructible) }

    /// Hardness of this material (used by burrowing creatures to decide if they
    /// can excavate it). Higher values require more digPower.
    public var hardness: Int { Int(properties.hardness) }

    /// True for materials the worm traverses without excavating (hardness 0).
    public static func isPassThrough(_ material: Material) -> Bool {
        material.properties.tags.contains(.passThrough)
    }

    /// True for powder materials (sand, gunpowder, gold, corpse, bone, ash, topsoil, coal) that slide diagonally
    /// and participate in pressure-based horizontal spread.
    public var isPowder: Bool { properties.phase == .powder }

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

    public var blocksCharacter: Bool { properties.tags.contains(.blocksCharacter) }

    /// True for the liquid-phase materials (water, oil, lava, acid, blood, slime,
    /// magicLiquid): the one definition of the set whose moves feed the chunk flow
    /// field. Steam and fire are gases; pitch blocks the character like a solid.
    public var isLiquid: Bool { Material.liquidByRawValue[Int(rawValue)] }

    /// `isLiquid` per raw value, built once from the catalog so the per-move check
    /// in the material pass is a table lookup.
    private static let liquidByRawValue: [Bool] = {
        var table = [Bool](repeating: false, count: 256)
        for material in Material.allCases {
            table[Int(material.rawValue)] = material.properties.phase == .liquid
        }
        return table
    }()

    /// Canonical asset name for this material (single source of truth for audio keys).
    /// Preserves camelCase for `magicLiquid` and `sanctuaryWall` to match goal literals.
    public var assetName: String { properties.assetName.description }
}

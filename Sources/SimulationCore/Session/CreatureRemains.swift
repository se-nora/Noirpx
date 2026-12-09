/// Lays out the cells a dead creature leaves behind. Pure and RNG-free: the
/// same species, origin, and placeability always give the same cells.
public enum CreatureRemains {
    /// Most remains cells one death can produce.
    public static let maxCellsPerDeath = 24

    /// Remains for one death: `deathFluid` x `bloodCellCount`, then `.corpse` x
    /// `corpseCellCount`, then `.bone` x `boneGibCount`, truncated to
    /// `maxCellsPerDeath`. Cells are assigned in scan order (row ascending from
    /// `origin.y`, then x ascending from `origin.x`) over the body width and
    /// `height + ceil(count / width)` rows; unplaceable cells are skipped, so
    /// fewer placeable cells yield fewer remains, never more.
    public static func layout(species: CreatureSpecies, origin: CellPosition,
                              isPlaceable: (CellPosition) -> Bool) -> [RemainsCell] {
        var materials: [Material] = []
        materials.append(contentsOf: repeatElement(species.deathFluid, count: max(0, species.bloodCellCount)))
        materials.append(contentsOf: repeatElement(Material.corpse, count: max(0, species.corpseCellCount)))
        materials.append(contentsOf: repeatElement(Material.bone, count: max(0, species.boneGibCount)))
        if materials.count > maxCellsPerDeath {
            materials.removeLast(materials.count - maxCellsPerDeath)
        }
        guard !materials.isEmpty else { return [] }

        let width = max(1, species.width)
        let rows = max(0, species.height) + (materials.count + width - 1) / width
        var cells: [RemainsCell] = []
        cells.reserveCapacity(materials.count)
        for row in 0..<rows {
            for dx in 0..<width {
                guard cells.count < materials.count else { return cells }
                let position = CellPosition(x: origin.x + dx, y: origin.y + row)
                if isPlaceable(position) {
                    cells.append(RemainsCell(position: position, material: materials[cells.count]))
                }
            }
        }
        return cells
    }
}

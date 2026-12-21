/// A themed structure stamped into a biome's rock: a patterned interior
/// inside a one-cell solid ring, reachable only by digging.
public struct CaveStructure: Equatable, Sendable {
    /// The structure's theme.
    public let kind: CaveStructureKind
    /// Structure center.
    public let center: CellPosition
    /// Solid ring cells around the interior, as grid indices
    /// (`gy * width + gx`, the flat cell index of the generated grid).
    public let wallCells: Set<Int>
    /// Interior cells and the material the pattern put in each, keyed by grid
    /// index (`gy * width + gx`, as in `wallCells`).
    public let interiorMaterials: [Int: Material]
}

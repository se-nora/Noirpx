/// Raw values of the materials in and around one tile: the tile itself, one
/// column to the left, two to the right, one row below and two above. That is
/// every cell a unit's rules look at, corners included, so a unit never looks up
/// a neighbour chunk. The owner fills it before the units run; a unit updates it
/// with its own phase changes. No other unit of the same turn writes a cell in it.
struct ThermalExchangeWindow {
    /// Stands for a cell of a missing or inactive chunk: neither a material nor
    /// an open face, so it insulates.
    static let missing = UInt8.max
    static let side = PhasedChunkTable.tileSize + 3
    static let cellCount = side * side

    let materials: UnsafeMutablePointer<UInt8>

    /// Index of the cell at tile coordinates -1...33.
    @inline(__always)
    static func index(x: Int, y: Int) -> Int { (y + 1) * side + x + 1 }

    /// Empty cells beside the one at `index`.
    @inline(__always)
    func openFaces(at index: Int) -> Int {
        let empty = Material.empty.rawValue
        return (materials[index - 1] == empty ? 1 : 0) + (materials[index + 1] == empty ? 1 : 0)
            + (materials[index - Self.side] == empty ? 1 : 0) + (materials[index + Self.side] == empty ? 1 : 0)
    }

    /// Whether a cell of `row` at `index` has the product of its cooling edge
    /// beside it. False for materials that need none.
    @inline(__always)
    func isNucleated(at index: Int, _ row: ThermalProperties) -> Bool {
        guard let edge = row.cooling, edge.unnucleatedTemperature != nil else { return false }
        let product = edge.product.rawValue
        return materials[index - 1] == product || materials[index + 1] == product
            || materials[index - Self.side] == product || materials[index + Self.side] == product
    }

    /// Whether the cell is below its nucleated freezing point and touches the
    /// product, so it starts to change before anything flows.
    @inline(__always)
    func startsNucleation(at index: Int, _ state: ThermalCellState, _ row: ThermalProperties) -> Bool {
        guard let edge = row.cooling, edge.unnucleatedTemperature != nil,
              state.temperature < edge.temperature else { return false }
        return isNucleated(at: index, row)
    }
}

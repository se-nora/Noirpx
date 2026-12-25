/// What waiting debris meets in one chunk, one word per cell row: bit x of
/// element y is the chunk's local cell (x, y).
struct DebrisChunkRows {
    /// Cells debris may enter that hold nothing.
    var empty: [UInt64]
    /// Cells debris may enter that hold liquid, powder, gas or fire.
    var filled: [UInt64]
    /// The player's body cells, whatever they hold.
    var body: [UInt64]

    /// A chunk debris may not enter.
    static let closed = DebrisChunkRows(empty: noCells, filled: noCells, body: noCells)
    static let noCells = [UInt64](repeating: 0, count: SimulationGrid.chunkSize)

    static let emptyClass: UInt8 = 1
    static let filledClass: UInt8 = 2
    /// `emptyClass`, `filledClass` or 0 (static, a wall) per material raw value.
    static let classByRawValue: [UInt8] = {
        var table = [UInt8](repeating: 0, count: 256)
        for material in Material.allCases {
            switch material.properties.phase {
            case .empty: table[Int(material.rawValue)] = emptyClass
            case .static: break
            case .powder, .liquid, .gas, .energy: table[Int(material.rawValue)] = filledClass
            }
        }
        return table
    }()
}

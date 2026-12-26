/// What took a debris particle's material out of the grid. Raw values are saved.
public enum DebrisOrigin: UInt8, Sendable {
    /// An explosion destroyed the cell.
    case explosion = 0
    /// A material throw (`MaterialThrow`) took the cell.
    case thrown = 1
}

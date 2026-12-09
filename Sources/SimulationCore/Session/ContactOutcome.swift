/// What one acting cell's action means for material-contact audio.
enum ContactOutcome: Equatable {
    case none
    case burning
    case reaction(other: Material, position: CellPosition, intensity: UInt8)
}

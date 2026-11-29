/// Candidate position for a specific kind in a specific band.
internal struct SpawnCandidate: Equatable, Sendable {
    let pos: CellPosition
    let kind: Creature.Kind
    let bandIndex: Int
    let entry: SpawnTableEntry
}
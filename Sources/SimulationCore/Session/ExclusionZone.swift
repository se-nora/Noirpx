/// Hard exclusion zone where no spawns may occur.
internal struct ExclusionZone: Equatable, Sendable {
    let center: CellPosition
    let radius: Int
    let kind: ExclusionKind
}
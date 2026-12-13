/// A stateful `StreamedRun` residency input as a value: GamePresentation's
/// `StreamedRunCamera` conforms, so a consumer that must not import
/// presentation (the scenario library) can still stream by the camera's
/// chunk priorities. Copying a source copies its state.
public protocol StreamedRunResidencySource: Sendable {
    /// The residency for `focus`; called exactly once per run step.
    mutating func residency(focus: CellPosition) -> StreamedRun.Residency
}

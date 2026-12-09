/// Outcome of a change to the run's active wand (`CaveRun.wands[0]`).
/// Every case except `.applied` leaves the run unchanged.
public enum ActiveWandEditResult: Equatable, Sendable {
    case applied
    /// The run holds no wand.
    case noActiveWand
    /// A committed slot buffer does not have the wand's slot count.
    case slotCountMismatch(expected: Int, actual: Int)
    /// A slot index is outside 0..<capacity.
    case slotIndexOutOfRange(index: Int, capacity: Int)
}

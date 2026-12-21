/// Result of rerolling the shop of a sanctuary visit.
public enum SanctuaryRerollResult: Sendable, Equatable {
    /// The price was paid and the unsold offers were replaced.
    case rerolled
    /// The run is not in a sanctuary.
    case notInSanctuary
    /// The visit's reroll was used already.
    case alreadyUsed
    /// The run holds less gold than `SanctuaryVisit.rerollPrice`.
    case insufficientGold
}

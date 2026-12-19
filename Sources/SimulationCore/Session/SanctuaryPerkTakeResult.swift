/// Result of taking the free perk of a sanctuary visit.
public enum SanctuaryPerkTakeResult: Equatable, Sendable {
    /// The perk was taken and applied.
    case taken(PerkType)
    /// The run is not in a sanctuary.
    case notInSanctuary
    /// The visit's perk was taken already.
    case alreadyTaken
    /// The perk is not one of the visit's offers.
    case notOffered
    /// The run holds the perk already, so `selectPerk` refused it. Save
    /// validation keeps an offer from being held, so this is a defence only.
    case alreadyActive
}

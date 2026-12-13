/// One creature roster entry of a depth band, as the spawn plan draws it.
struct CreatureRosterSlot: Equatable, Sendable {
    let kind: Creature.Kind
    /// Share of the 65,536 rolls of a slot: `256 * countBudget * depthScaling`,
    /// rounded.
    let weight: Int
    let width: Int
    let height: Int
    let rules: [String]
    let species: CreatureSpecies
}

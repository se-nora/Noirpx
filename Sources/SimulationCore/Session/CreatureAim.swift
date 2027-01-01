/// Where a creature's target is: the player or another creature.
public struct CreatureAim: Equatable, Sendable {
    /// The target's lower-left cell: what shots and dashes aim at.
    public let anchor: CellPosition
    /// The target's center cell: what distances and sight are measured to.
    public let center: CellPosition

    /// The player, whose lower-left cell is `characterPosition`.
    public init(characterPosition: CellPosition) {
        anchor = characterPosition
        center = CellPosition(x: characterPosition.x + FixtureCharacter.width / 2,
                              y: characterPosition.y + FixtureCharacter.height / 2)
    }

    /// Another creature.
    init(creature: Creature) {
        anchor = creature.position
        center = creature.center
    }
}

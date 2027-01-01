/// What a creature's tick aims at: the player, another creature, or nothing.
enum CreatureTargetMode {
    /// The player: noticing, territory, chase and attack as always.
    case player
    /// Another creature, passed as the `CreatureAim` and `characterBody`;
    /// the player standing in the creature's territory is not noticed.
    case creature
    /// No target: the creature notices nothing, never attacks or touches,
    /// and a chase or attack drops back to wander.
    case none
}

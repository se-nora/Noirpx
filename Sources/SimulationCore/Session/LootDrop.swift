/// One item a dead creature drops as a pickup.
public enum LootDrop: Equatable, Sendable {
    /// Gold credited to `CaveRun.runGold` on collection.
    case gold(amount: Int)
    /// A filled flask poured into the player's `Flask` on collection.
    case flask(FlaskFill)
}

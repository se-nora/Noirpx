/// One item a dead creature drops as a pickup.
public enum LootDrop: Equatable, Sendable {
    /// Gold credited to the run's gold total (`CaveRun.runGold`,
    /// `StreamedRun.runGold`) on collection.
    case gold(amount: Int)
    /// A filled flask poured into the player's `Flask` on collection.
    case flask(FlaskFill)
    /// A wand part appended to `CaveRun.carriedParts` on collection.
    case wandPart(WandPart)
}

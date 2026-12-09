/// One weighted outcome of a loot roll.
public struct LootEntry: Equatable, Sendable {
    /// The drop this entry yields; `nil` means the roll yields nothing.
    public let drop: LootDrop?
    /// Relative weight among the table's candidate entries.
    public let weight: Int

    public init(drop: LootDrop?, weight: Int) {
        self.drop = drop
        self.weight = weight
    }
}

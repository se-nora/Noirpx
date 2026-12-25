/// A loot drop lying in the world, owned by `CaveRun` or, for a streamed run,
/// `StreamedRun`'s `StreamedGold` (gold only) as session state. It
/// falls one cell per tick until terrain blocks it, is collected on contact,
/// and expires after `lifetimeTicks`. Not part of the snapshot, its digest or
/// the session digest. Run saves carry it; array order is id order.
public struct PickupEntity: Equatable, Sendable {
    /// Run-unique id, assigned in spawn order.
    public let id: UInt64
    /// What collecting this pickup grants.
    public let drop: LootDrop
    /// Cell the pickup occupies.
    public var position: CellPosition
    /// Ticks left before the pickup expires.
    public var remainingTicks: Int

    /// Pickup lifetime: 30 s at 60 Hz.
    public static let lifetimeTicks = 1800

    public init(id: UInt64, drop: LootDrop, position: CellPosition,
                remainingTicks: Int = PickupEntity.lifetimeTicks) {
        self.id = id
        self.drop = drop
        self.position = position
        self.remainingTicks = remainingTicks
    }
}

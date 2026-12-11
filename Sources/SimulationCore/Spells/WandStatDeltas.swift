/// Signed adjustments a wand part applies to the base wand stats.
///
/// Negative `castDelayDelta`, `rechargeDelta`, and `spreadDelta` are
/// improvements (shorter delay, faster recharge, tighter spread).
public struct WandStatDeltas: Equatable, Sendable {
    /// Change to `Wand.capacity` (spell slots).
    public var capacityDelta: Int8
    /// Change to `Wand.castDelayTicks`.
    public var castDelayDelta: Int16
    /// Change to `Wand.rechargeTimeTicks`.
    public var rechargeDelta: Int16
    /// Change to `Wand.manaMax`.
    public var manaMaxDelta: Int8
    /// Change to `Wand.manaRegenPerTick`.
    public var manaRegenDelta: Int8
    /// Change to `Wand.spreadDegrees`.
    public var spreadDelta: Int8

    public init(capacityDelta: Int8 = 0,
                castDelayDelta: Int16 = 0,
                rechargeDelta: Int16 = 0,
                manaMaxDelta: Int8 = 0,
                manaRegenDelta: Int8 = 0,
                spreadDelta: Int8 = 0) {
        self.capacityDelta = capacityDelta
        self.castDelayDelta = castDelayDelta
        self.rechargeDelta = rechargeDelta
        self.manaMaxDelta = manaMaxDelta
        self.manaRegenDelta = manaRegenDelta
        self.spreadDelta = spreadDelta
    }

    /// No change to any stat.
    public static let zero = WandStatDeltas()
}

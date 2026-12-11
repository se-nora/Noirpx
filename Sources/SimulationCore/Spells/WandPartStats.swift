/// Tier table, scaling rule, and base wand for wand parts. Integer math only.
///
/// Tier-0 deltas (negative castDelay, recharge, and spread are improvements):
///
/// | Part    | capacity | castDelay | recharge | manaMax | manaRegen | spread |
/// |---------|----------|-----------|----------|---------|-----------|--------|
/// | core    | +2       | 0         | 0        | +30     | 0         | 0      |
/// | grip    | 0        | -3        | -10      | 0       | 0         | 0      |
/// | emitter | 0        | 0         | 0        | 0       | +1        | -2     |
///
/// Tier 1 scales every delta by 3/2 and tier 2 by 2, rounding half away from zero.
public enum WandPartStats {
    /// Highest tier; larger tier values are clamped to it.
    public static let maximumTier: UInt8 = 2

    /// The wand every composition starts from, before any part is applied.
    public static let baseStats: Wand = Wand(slots: [nil],
                                             activeSlotIndex: 0,
                                             capacity: 1,
                                             castDelayTicks: 20,
                                             rechargeTimeTicks: 60,
                                             manaMax: 30,
                                             manaRegenPerTick: 1,
                                             spreadDegrees: 10)

    /// `min(tier, maximumTier)`.
    public static func clampedTier(_ tier: UInt8) -> UInt8 {
        min(tier, maximumTier)
    }

    /// The tier-0 deltas of a part type (see the table above).
    public static func tierZeroDeltas(for partType: WandPartType) -> WandStatDeltas {
        switch partType {
        case .core:
            return WandStatDeltas(capacityDelta: 2, manaMaxDelta: 30)
        case .grip:
            return WandStatDeltas(castDelayDelta: -3, rechargeDelta: -10)
        case .emitter:
            return WandStatDeltas(manaRegenDelta: 1, spreadDelta: -2)
        }
    }

    /// The deltas of a part type at a tier (tier clamped to `0...maximumTier`):
    /// every tier-0 delta passed through `scaled(_:tier:)`, saturating to the field type.
    public static func deltas(for partType: WandPartType, tier: UInt8) -> WandStatDeltas {
        let zero = tierZeroDeltas(for: partType)
        return WandStatDeltas(
            capacityDelta: Int8(clamping: scaled(Int(zero.capacityDelta), tier: tier)),
            castDelayDelta: Int16(clamping: scaled(Int(zero.castDelayDelta), tier: tier)),
            rechargeDelta: Int16(clamping: scaled(Int(zero.rechargeDelta), tier: tier)),
            manaMaxDelta: Int8(clamping: scaled(Int(zero.manaMaxDelta), tier: tier)),
            manaRegenDelta: Int8(clamping: scaled(Int(zero.manaRegenDelta), tier: tier)),
            spreadDelta: Int8(clamping: scaled(Int(zero.spreadDelta), tier: tier)))
    }

    /// Scales a tier-0 value: tier 0 is `value`, tier 1 is `value * 3 / 2`
    /// rounded half away from zero, tier 2 is `value * 2`. Tier is clamped first.
    /// Intended for Int8/Int16-sized values; the multiplications wrap instead of trapping.
    public static func scaled(_ value: Int, tier: UInt8) -> Int {
        switch clampedTier(tier) {
        case 0:
            return value
        case 1:
            return divideRoundingHalfAwayFromZero(3 &* value, by: 2)
        default:
            return 2 &* value
        }
    }

    /// `numerator / denominator` rounded to nearest, ties away from zero.
    /// Preconditions: `denominator > 0` and `|numerator| < 2^61`.
    static func divideRoundingHalfAwayFromZero(_ numerator: Int, by denominator: Int) -> Int {
        let divisor = UInt(denominator)
        let rounded = (numerator.magnitude &* 2 &+ divisor) / (2 &* divisor)
        return numerator < 0 ? -Int(rounded) : Int(rounded)
    }
}

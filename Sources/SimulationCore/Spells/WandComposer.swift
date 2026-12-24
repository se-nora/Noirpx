/// Deterministic assembly of a `Wand` from wand parts.
///
/// Pure: results depend only on the parts and `baseSeed`. Variance uses a local
/// `SplitMix64` per part, never the simulation or world-gen RNG streams.
public enum WandComposer {
    /// Allowed `Wand.capacity` after composition.
    public static let capacityRange = 1...8
    /// Allowed `Wand.manaMax` after composition.
    public static let manaMaxRange = 1...255
    /// Allowed `Wand.manaRegenPerTick` after composition.
    public static let manaRegenRange = 0...255
    /// Allowed `Wand.spreadDegrees` after composition.
    public static let spreadRange = 0...45

    /// 64-bit FNV-1a of the string's UTF-8 bytes. Stable across processes and
    /// platforms, unlike a per-process string hash.
    public static func fnv1a64(_ text: String) -> UInt64 {
        stableStringHash(text)
    }

    /// The part's deltas after variance: each of the six fields is scaled by a
    /// factor in 90.0%...110.0% (permille steps), rounded half away from zero.
    ///
    /// The generator is `SplitMix64(seed: baseSeed ^ fnv1a64(part.partId))`. Six
    /// values are always drawn, in the order capacity, castDelay, recharge,
    /// manaMax, manaRegen, spread (even when a delta is 0), each as
    /// `Int(next() % 201) - 100` permille. Parts with identical `partId` get
    /// identical variance for a given `baseSeed`.
    public static func variedDeltas(for part: WandPart, baseSeed: UInt64) -> WandStatDeltas {
        var rng = SplitMix64(seed: baseSeed ^ fnv1a64(part.partId))
        let deltas = part.statDeltas

        func varied(_ delta: Int) -> Int {
            let permille = Int(rng.next() % 201) - 100
            return WandPartStats.divideRoundingHalfAwayFromZero(delta * (1000 + permille), by: 1000)
        }

        let capacity = varied(Int(deltas.capacityDelta))
        let castDelay = varied(Int(deltas.castDelayDelta))
        let recharge = varied(Int(deltas.rechargeDelta))
        let manaMax = varied(Int(deltas.manaMaxDelta))
        let manaRegen = varied(Int(deltas.manaRegenDelta))
        let spread = varied(Int(deltas.spreadDelta))
        return WandStatDeltas(capacityDelta: Int8(clamping: capacity),
                              castDelayDelta: Int16(clamping: castDelay),
                              rechargeDelta: Int16(clamping: recharge),
                              manaMaxDelta: Int8(clamping: manaMax),
                              manaRegenDelta: Int8(clamping: manaRegen),
                              spreadDelta: Int8(clamping: spread))
    }

    /// Builds a wand from `WandPartStats.baseStats` plus the varied deltas of every part.
    ///
    /// Sums are order independent. Capacity is clamped to `capacityRange`, manaMax
    /// to `manaMaxRange`, manaRegen to `manaRegenRange`, spread to `spreadRange`;
    /// cast delay and recharge are clamped to `>= 0` with no upper bound. The wand
    /// has empty slots sized to its capacity and `activeSlotIndex` 0. No parts
    /// returns the base stats. The wand's flags are the union of every part's
    /// flags; they never change a stat.
    public static func composeWand(parts: [WandPart], baseSeed: UInt64) -> Wand {
        let base = WandPartStats.baseStats
        var capacity = base.capacity
        var castDelay = base.castDelayTicks
        var recharge = base.rechargeTimeTicks
        var manaMax = Int(base.manaMax)
        var manaRegen = Int(base.manaRegenPerTick)
        var spread = base.spreadDegrees
        var flags: WandPartFlags = []

        for part in parts {
            let varied = variedDeltas(for: part, baseSeed: baseSeed)
            capacity += Int(varied.capacityDelta)
            castDelay += Int(varied.castDelayDelta)
            recharge += Int(varied.rechargeDelta)
            manaMax += Int(varied.manaMaxDelta)
            manaRegen += Int(varied.manaRegenDelta)
            spread += Int(varied.spreadDelta)
            flags.formUnion(part.flags)
        }

        let finalCapacity = clamp(capacity, to: capacityRange)
        return Wand(slots: Array(repeating: nil, count: finalCapacity),
                    activeSlotIndex: 0,
                    capacity: finalCapacity,
                    castDelayTicks: max(castDelay, 0),
                    rechargeTimeTicks: max(recharge, 0),
                    manaMax: UInt8(clamp(manaMax, to: manaMaxRange)),
                    manaRegenPerTick: UInt8(clamp(manaRegen, to: manaRegenRange)),
                    spreadDegrees: clamp(spread, to: spreadRange),
                    flags: flags)
    }

    private static func clamp(_ value: Int, to range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }
}

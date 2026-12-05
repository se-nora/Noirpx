/// Fixed-size health meter shared by the HUD and the stats overlay. The meter
/// has `segmentCount` segments regardless of the hit-point pool, so a large pool
/// (or a perk bonus) never changes how wide the meter is drawn.
public enum HealthMeter {
    /// Number of segments in the health meter.
    public static let segmentCount = 10

    /// Filled-segment flags for the meter. Filled segments =
    /// ceil(health * segmentCount / maxHealth), so any nonzero health shows at
    /// least one segment and 0 health shows none. Returns `nil` when there is no
    /// run (`health` nil) or `maxHealth` is missing or not positive.
    public static func segments(health: Int?, maxHealth: Int?) -> [Bool]? {
        guard let health, let maxHealth, maxHealth > 0 else { return nil }
        let filled = min(max((health * segmentCount + maxHealth - 1) / maxHealth, 0), segmentCount)
        return (0..<segmentCount).map { $0 < filled }
    }
}

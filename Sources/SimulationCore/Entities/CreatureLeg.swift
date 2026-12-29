/// One leg as `CreatureMotion` moves it.
struct CreatureLeg: Equatable, Sendable {
    let limb: CreatureLimb
    /// Q8, relative to the box origin, where the foot stands.
    let foot: FixedPoint
    /// Whether this leg is half a gait cycle ahead of the others.
    let isHalfCycleAhead: Bool
    /// Q8 distance from `foot` to the middle of its steps.
    var stepCenter = 0
    /// Whether the foot is lifted when the creature rears.
    let isFront: Bool
}

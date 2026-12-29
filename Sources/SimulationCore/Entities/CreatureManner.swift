/// How a kind moves, measured once from its species and its figure.
struct CreatureManner: Equatable, Sendable {
    let boxWidth: Int32
    let boxHeight: Int32
    let moveInterval: Int
    let windUpTicks: Int
    let attackCooldown: Int
    let isClimber: Bool
    let isCaster: Bool
    /// Q8 distance of one gait cycle.
    var stride: Int
    let beatRate: Int
    let beatReach: Int
    /// Whether the hands are above the shoulders at rest, so that they strike
    /// downwards instead of upwards.
    let holdsArmsUp: Bool
}

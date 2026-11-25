/// A hopper jump arc: a fixed sequence of cell-position offsets applied once
/// per hop tick from launch to landing. Replay-stable: no RNG involved.
public struct HopperJump: Equatable, Sendable {
    /// Offsets applied each hop tick, in order from launch to landing.
    public let offsets: [CellPosition]
}
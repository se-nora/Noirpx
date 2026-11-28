/// Velocity of an audio event source in cells per tick.
///
/// Carried by `AudioEvent` for Doppler pitch shift (next goal: `audio-doppler`).
/// Int8 fits typical speeds (±127 cells/tick).
public struct CellVelocity: Equatable, Hashable, Sendable {
    /// Horizontal velocity in cells/tick (positive = right).
    public let dx: Int8
    /// Vertical velocity in cells/tick (positive = down).
    public let dy: Int8

    public init(dx: Int8, dy: Int8) {
        self.dx = dx
        self.dy = dy
    }

    /// Stationary velocity.
    public static let zero = CellVelocity(dx: 0, dy: 0)
}

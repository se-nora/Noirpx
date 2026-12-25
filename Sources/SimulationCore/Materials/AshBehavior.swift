/// Burnt remains: a light powder that settles like sand but rests on liquids
/// instead of sinking through them, and does not burn.
final class AshBehavior: MovingBehavior, @unchecked Sendable {
    override func offsets(direction: Int) -> MoveOffsets {
        MoveOffsets((0, -1), (direction, -1), (-direction, -1))
    }
}

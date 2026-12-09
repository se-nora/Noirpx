/// Burnt remains: a light powder that settles like sand but rests on liquids
/// instead of sinking through them, and does not burn.
final class AshBehavior: MovingBehavior, @unchecked Sendable {
    override var hardness: Int { 5 }
    override var isPowder: Bool { true }
    override func offsets(direction: Int) -> [(Int, Int)] {
        [(0, -1), (direction, -1), (-direction, -1)]
    }
}

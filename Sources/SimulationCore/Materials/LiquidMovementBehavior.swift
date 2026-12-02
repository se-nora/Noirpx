class LiquidMovementBehavior: MovingBehavior, @unchecked Sendable {
    override func offsets(direction: Int) -> [(Int, Int)] {
        let horizontal: [(Int, Int)] = direction >= 0 ? [(1, 0), (-1, 0)] : [(-1, 0), (1, 0)]
        return [(0, -1), (direction, -1), (-direction, -1)] + horizontal
    }
}
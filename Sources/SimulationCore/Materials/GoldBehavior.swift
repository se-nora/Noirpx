final class GoldBehavior: MovingBehavior, @unchecked Sendable {
    override var hardness: Int { 60 }
    override var isPowder: Bool { true }
    override func canDisplace(_ material: Material, dy: Int) -> Bool {
        material == .water || material == .oil
    }
    override var acts: Bool { true }
    override var usesDirection: Bool { true }
    override func offsets(direction: Int) -> [(Int, Int)] {
        [(0, -1), (direction, -1), (-direction, -1)]
    }
}

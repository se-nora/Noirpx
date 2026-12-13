final class WaterBehavior: LiquidMovementBehavior, @unchecked Sendable {
    override func canDisplace(_ material: Material, dy: Int) -> Bool {
        material == .oil && dy < 0
    }
}
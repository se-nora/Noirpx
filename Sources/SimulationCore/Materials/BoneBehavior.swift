/// Bone gibs: an inert powder that settles like sand and does not burn.
final class BoneBehavior: MovingBehavior, @unchecked Sendable {
    override func canDisplace(_ material: Material, dy: Int) -> Bool {
        material == .water || material == .oil
    }
    override func offsets(direction: Int) -> MoveOffsets {
        MoveOffsets((0, -1), (direction, -1), (-direction, -1))
    }
}

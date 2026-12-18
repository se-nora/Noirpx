import Foundation

/// Base class for flammable powder materials. Inherits from MovingBehavior,
/// inlines flammable logic (receiveHeat, ignition check) because Swift doesn't
/// support multiple inheritance.
/// Flammable logic (receiveHeat, ignition check) is implemented in CoalBehavior.resolve;
/// this base only provides movement + acts/usesDirection/offsets/canDisplace for powder.
class FlammableMovingBehavior: MovingBehavior, @unchecked Sendable {
    override var acts: Bool { true }
    override var usesDirection: Bool { true }
    override func offsets(direction: Int) -> [(Int, Int)] { [(0, -1), (direction, -1), (-direction, -1)] }
    override func canDisplace(_ material: Material, dy: Int) -> Bool {
        material == .water || material == .oil
    }
}
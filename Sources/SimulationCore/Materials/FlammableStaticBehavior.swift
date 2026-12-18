import Foundation

/// Base class for flammable static materials. Inherits from MaterialBehavior
/// (SolidBehavior is final), inlines flammable logic because Swift doesn't
/// support multiple inheritance.
/// Flammable logic (receiveHeat, ignition check) is implemented in WoodBehavior.resolve;
/// this base only provides acts/usesDirection for static materials.
class FlammableStaticBehavior: MaterialBehavior, @unchecked Sendable {
    override var acts: Bool { true }
    override var usesDirection: Bool { false }
}
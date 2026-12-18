import Foundation

/// Sedimentary rock — inert static material.
final class SandstoneBehavior: MaterialBehavior, @unchecked Sendable {
    override var acts: Bool { false }
    override var usesDirection: Bool { false }
}
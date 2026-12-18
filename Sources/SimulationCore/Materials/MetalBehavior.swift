import Foundation

/// Hardest tier — inert static; acid-resistant (corrodibility=0).
final class MetalBehavior: MaterialBehavior, @unchecked Sendable {
    override var acts: Bool { false }
    override var usesDirection: Bool { false }
}
import Foundation

/// Brittle, acid-proof; semi-transparent.
final class GlassBehavior: MaterialBehavior, @unchecked Sendable {
    override var acts: Bool { false }
    override var usesDirection: Bool { false }
}